import Foundation
import OSLog

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var profiles: [AccountProfile] = []
    @Published private(set) var activeProfileID: UUID?
    @Published var isAddSheetPresented = false
    @Published var editingProfile: AccountProfile?
    @Published var isBusy = false
    @Published var loginInProgress = false
    @Published private(set) var loginProfileID: UUID?
    @Published private(set) var resettingProfileID: UUID?
    @Published private(set) var loginBannerTitle = "Brauzerdə girişi tamamlayın"
    @Published private(set) var loginBannerDetail = "OpenAI giriş pəncərəsi bağlandıqdan sonra profil avtomatik əlavə ediləcək."
    @Published var notice: AppNotice?
    @Published var pendingLoginRenewal: AccountProfile?
    @Published private(set) var credentialProfileIDs: Set<UUID> = []
    @Published private(set) var usageByProfile: [UUID: UsageLoadState] = [:]
    @Published private(set) var isRefreshingUsage = false
    @Published private(set) var isStartingAllLimits = false
    @Published private(set) var limitStartProgressText = ""
    @Published private(set) var consumptionStatus: [UUID: String] = [:]
    @Published private(set) var stopConsumptionRequested = false
    @Published private(set) var isSynchronizingCurrentAccount = false
    @Published private(set) var detectedCurrentAccountLabel = ""
    @Published private(set) var isAddingDetectedCurrentAccount = false
    @Published private(set) var isPreviewMode = false
    @Published private(set) var storageAvailable = true
    @Published private(set) var profileIdentities: [UUID: CodexAccountIdentity] = [:]
    @Published private(set) var credentialErrors: [UUID: String] = [:]
    private var preferredActiveProfileID: UUID?
    private var previousUsage: [UUID: AccountRateLimits] = [:]
    private var groups: ProfileGroups { ProfileGroups(identities: profileIdentities) }
    private let automaticLimitMonitor = AutomaticLimitMonitor()
    private var backgroundPoll: Task<Void, Never>?
    private var nextCredentialCheck = Date.distantPast
    private let automaticUsageLog = Logger(subsystem: "az.camals.codex-account-switcher", category: "AutomaticLimit")

    var canMutateAccounts: Bool {
        !isPreviewMode && storageAvailable && !isBusy && !isStartingAllLimits && !hasUsageRequestInFlight
    }

    func profileRelationship(_ id: UUID) -> String? {
        let duplicates = groups.duplicates(of: id).count
        if duplicates > 1 { return "Eyni hesab və workspace · \(duplicates) profil" }
        let shared = groups.sharedWorkspaceCount(for: id)
        return shared > 1 ? "Ortaq workspace · \(shared) hesab" : nil
    }

    func emailDiffers(for profile: AccountProfile) -> Bool {
        guard profile.accountLabel.contains("@"), let email = profileIdentities[profile.id]?.email else { return false }
        return email.caseInsensitiveCompare(profile.accountLabel) != .orderedSame
    }

    func canRepairDuplicate(_ profile: AccountProfile) -> Bool {
        profile.id != activeProfileID && emailDiffers(for: profile)
            && groups.duplicates(of: profile.id).count > 1
    }

    func sharesActiveLogin(_ profile: AccountProfile) -> Bool {
        guard let activeProfileID, activeProfileID != profile.id else { return false }
        return groups.duplicates(of: activeProfileID).contains(profile.id)
    }

    func repairDuplicate(_ profile: AccountProfile) {
        guard canMutateAccounts else { return }
        reconcileActive()
        guard canRepairDuplicate(profile) else { return }
        renewLogin(for: profile, repair: true)
    }

    private var storeLock: ProfileStoreLock?
    private let store: ProfileStore
    private let codex: CodexManager

    init(
        store: ProfileStore = ProfileStore(),
        codex: CodexManager? = nil,
        preview: Bool = ProcessInfo.processInfo.environment["CODEX_SWITCHER_PREVIEW_DATA"] == "1"
    ) {
        self.store = store
        self.codex = codex ?? CodexManager(profileStore: store)
        if preview {
            isPreviewMode = true
            let now = Date()
            let personal = AccountProfile(
                name: "Şəxsi hesab",
                accountLabel: "personal@example.com",
                profileDescription: "Gündəlik şəxsi layihələr və araşdırmalar",
                colorHex: ProfileColor.blue.rawValue,
                createdAt: now.addingTimeInterval(-11 * 86_400),
                lastActivatedAt: now,
                lastKnownPlanType: "plus",
                planStartedAt: now.addingTimeInterval(-11 * 86_400)
            )
            let work = AccountProfile(
                name: "İş hesabı",
                accountLabel: "work@example.com",
                profileDescription: "Müştəri layihələri üçün əsas profil",
                colorHex: ProfileColor.violet.rawValue,
                createdAt: now.addingTimeInterval(-37 * 86_400),
                lastKnownPlanType: "pro",
                planStartedAt: now.addingTimeInterval(-8 * 86_400)
            )
            let projects = AccountProfile(
                name: "Layihələr",
                accountLabel: "projects@example.com",
                colorHex: ProfileColor.green.rawValue,
                createdAt: now.addingTimeInterval(-24 * 86_400),
                lastKnownPlanType: "free",
                planStartedAt: now.addingTimeInterval(-5 * 86_400)
            )
            profiles = [personal, work, projects]
            activeProfileID = personal.id
            credentialProfileIDs = Set(profiles.map(\.id))
            usageByProfile[personal.id] = .loaded(AccountRateLimits(
                primary: RateLimitWindow(usedPercent: 34, windowDurationMins: 300, resetsAt: now.addingTimeInterval(7_200).timeIntervalSince1970),
                secondary: RateLimitWindow(usedPercent: 72, windowDurationMins: 10_080, resetsAt: now.addingTimeInterval(259_200).timeIntervalSince1970),
                planType: "plus",
                fetchedAt: now,
                resetCreditsAvailable: 1
            ))
            usageByProfile[work.id] = .loaded(AccountRateLimits(
                primary: RateLimitWindow(usedPercent: 81, windowDurationMins: 300, resetsAt: now.addingTimeInterval(3_600).timeIntervalSince1970),
                secondary: RateLimitWindow(usedPercent: 28, windowDurationMins: 10_080, resetsAt: now.addingTimeInterval(432_000).timeIntervalSince1970),
                planType: "pro",
                fetchedAt: now
            ))
            usageByProfile[projects.id] = .loaded(AccountRateLimits(
                primary: RateLimitWindow(usedPercent: 12, windowDurationMins: 300, resetsAt: now.addingTimeInterval(10_800).timeIntervalSince1970),
                secondary: RateLimitWindow(usedPercent: 46, windowDurationMins: 10_080, resetsAt: now.addingTimeInterval(345_600).timeIntervalSince1970),
                planType: "free",
                fetchedAt: now
            ))
            return
        }
        load()
        Task(priority: .utility) { [weak self] in
            while !Task.isCancelled, self != nil {
                await self?.pollUsageInBackground()
                do { try await Task.sleep(for: AutomaticLimitMonitor.tick, tolerance: .seconds(2)) }
                catch { break }
            }
        }
    }

    func hasCredentials(_ profile: AccountProfile) -> Bool {
        credentialProfileIDs.contains(profile.id)
    }

    func requiresLogin(for profile: AccountProfile) -> Bool {
        if !hasCredentials(profile) { return true }
        if credentialErrors[profile.id] != nil { return true }
        if consumptionStatus[profile.id] == AuthenticationMessage.loginRequired { return true }
        if case .unavailable(let msg) = usageByProfile[profile.id], AuthenticationMessage.requiresLogin(msg) {
            return true
        }
        if case .stale(_, let msg) = usageByProfile[profile.id], AuthenticationMessage.requiresLogin(msg) {
            return true
        }
        return false
    }

    func usageState(for profile: AccountProfile) -> UsageLoadState? {
        usageByProfile[profile.id]
    }

    func plan(for profile: AccountProfile) -> AccountPlan? {
        if case .loaded(let limits)? = usageByProfile[profile.id], let plan = limits.plan {
            return plan
        }
        return profile.cachedPlan
    }

    func refreshAllUsage(retryCredentials: Bool = false) {
        guard canMutateAccounts, !isRefreshingUsage, !profiles.isEmpty else { return }
        if retryCredentials { reloadUnavailableCredentials() }
        reconcileActive()
        let targets = refreshTargets()
        guard !targets.isEmpty else { return }
        backgroundPoll?.cancel()
        isRefreshingUsage = true
        for profile in targets {
            for id in groups.duplicates(of: profile.id) { usageByProfile[id] = .loading }
        }
        Task {
            await backgroundPoll?.value
            await refreshTargets(targets, silently: false)
            isRefreshingUsage = false
        }
    }

    func refreshUsage(for profile: AccountProfile) {
        guard canMutateAccounts, !isRefreshingUsage, hasCredentials(profile),
              profileIdentities[profile.id]?.key != nil else { return }
        backgroundPoll?.cancel()
        for id in groups.duplicates(of: profile.id) { usageByProfile[id] = .loading }
        Task {
            await backgroundPoll?.value
            await refreshLimits(profile)
        }
    }

    private func refreshTargets(dueAt: Date? = nil) -> [AccountProfile] {
        var seen = Set<CodexAccountIdentity.Key>()
        return profiles.filter { profile in
            guard let key = profileIdentities[profile.id]?.key else {
                let message = credentialErrors[profile.id] ?? "Giriş məlumatı tapılmadı"
                if usageByProfile[profile.id] == nil || dueAt == nil { setUsageFailure(message, for: profile.id) }
                return false
            }
            return (dueAt.map { automaticLimitMonitor.isDue(key, at: $0) } ?? true) && seen.insert(key).inserted
        }
    }

    private func refreshTargets(_ targets: [AccountProfile], silently: Bool) async {
        let queues = Dictionary(grouping: targets) { profileIdentities[$0.id]?.key?.user ?? "" }
        await withTaskGroup(of: Void.self) { group in
            var pending = queues.values.makeIterator()
            for _ in 0..<3 {
                guard let queue = pending.next() else { break }
                group.addTask { await self.refreshQueue(queue, silently: silently) }
            }
            while await group.next() != nil {
                if !Task.isCancelled, let queue = pending.next() {
                    group.addTask { await self.refreshQueue(queue, silently: silently) }
                }
            }
        }
    }

    private func refreshQueue(_ profiles: [AccountProfile], silently: Bool) async {
        for profile in profiles {
            guard !Task.isCancelled else { return }
            await refreshLimits(profile, silently: silently)
        }
    }

    private func refreshLimits(_ profile: AccountProfile, silently: Bool = false) async {
        let ids = groups.duplicates(of: profile.id)
        guard let key = profileIdentities[profile.id]?.key else { return }
        do {
            let result = try await codex.fetchRateLimits(for: profile.id, known: profileIdentities, silently: silently)
            try Task.checkCancellation()
            for id in ids { record(result, for: id, silently: silently) }
            automaticLimitMonitor.observe(result, for: key, at: Date())
        } catch {
            guard !Task.isCancelled else { return }
            for id in ids { setUsageFailure(error.localizedDescription, for: id) }
            automaticLimitMonitor.deferAfterFailure(for: key, at: Date())
            if silently { automaticUsageLog.info("Background quota read failed.") }
        }
    }

    private func pollUsageInBackground() async {
        guard canMutateAccounts, !isRefreshingUsage, !profiles.isEmpty else { return }
        let now = Date()
        if now >= nextCredentialCheck {
            reloadUnavailableCredentials(silently: true)
            nextCredentialCheck = now.addingTimeInterval(300)
            let unavailable = profiles.count - credentialProfileIDs.count
            if unavailable > 0 { automaticUsageLog.info("Saved credentials unavailable for \(unavailable) profile(s).") }
        }
        automaticLimitMonitor.retainPolls(for: Set(profileIdentities.values.compactMap(\.key)))
        let targets = refreshTargets(dueAt: now)
        guard !targets.isEmpty else { return }
        let task = Task {
            await refreshTargets(targets, silently: true)
            guard !Task.isCancelled else { return }
            automaticUsageLog.info("Background quota scan checked \(targets.count) account(s).")
        }
        backgroundPoll = task
        await task.value
        backgroundPoll = nil
    }

    private func stopBackgroundPoll() async {
        backgroundPoll?.cancel()
        await backgroundPoll?.value
    }

    private func setUsageFailure(_ message: String, for id: UUID) {
        if let limits = previousUsage[id] { usageByProfile[id] = .stale(limits, message) }
        else { usageByProfile[id] = .unavailable(message) }
    }

    func useOnePercent(onlyActive: Bool) {
        guard canMutateAccounts, !isRefreshingUsage else { return }
        reconcileActive()
        let eligible = onlyActive ? profiles.filter { $0.id == activeProfileID } : profiles
        let targets = groups.usageTargets(eligible, active: activeProfileID)
        guard !targets.isEmpty else {
            notice = AppNotice(
                title: "Başladılacaq hesab yoxdur",
                message: "Heç bir profil üçün saxlanmış giriş məlumatı tapılmadı.",
                kind: .error
            )
            return
        }

        isStartingAllLimits = true
        stopConsumptionRequested = false
        let targetIDs = Set(targets.map(\.id))
        consumptionStatus = Dictionary(uniqueKeysWithValues: eligible.map {
            ($0.id, targetIDs.contains($0.id) ? "Növbədə" : "Buraxıldı · təkrar workspace və ya təsdiqlənməmiş giriş")
        })
        let skippedCount = eligible.count - targets.count

        Task {
            await stopBackgroundPoll()
            var reachedNames: [String] = []
            var partialResults: [(String, Double)] = []
            var failures: [(String, String)] = []

            var finishedCount = 0
            limitStartProgressText = "0 / \(targets.count) tamamlandı"
            await AccountConsumptionBatchRunner().run(
                profiles: targets,
                consume: { profile in await self.consumeOnePercent(for: profile) },
                completed: { outcome in
                    finishedCount += 1
                    self.limitStartProgressText = "\(finishedCount) / \(targets.count) tamamlandı"
                    switch outcome {
                    case .completed(let profile, let result):
                        if result.reachedTarget {
                            reachedNames.append(profile.name)
                        } else {
                            partialResults.append((profile.name, result.actualIncrease))
                        }
                    case .failed(let profile, let reason):
                        failures.append((profile.name, reason))
                    case .stopped:
                        break
                    }
                }
            )

            isStartingAllLimits = false
            limitStartProgressText = ""

            if stopConsumptionRequested {
                notice = AppNotice(title: "Əməliyyat dayandırıldı", message: "\(reachedNames.count) hesabda +1% təsdiqləndi. Digər nəticələr hesab kartlarında göstərilir.", kind: .information)
            } else if failures.isEmpty, partialResults.isEmpty {
                var message = "\(reachedNames.count) hesabda ən azı +1 faiz-bənd ölçüldü. Dəqiq artım hər hesabın kartında göstərilir."
                if skippedCount > 0 {
                    message += " \(skippedCount) profil buraxıldı (təkrar workspace və ya təsdiqlənməmiş giriş)."
                }
                notice = AppNotice(title: "1% istifadə tamamlandı", message: message, kind: .information)
            } else {
                var details = ["\(reachedNames.count) hesab 1% hədəfinə çatdı."]
                if !partialResults.isEmpty {
                    let partialText = partialResults.map { name, increase in
                        "\(name) (+\(increase.formatted(.number.precision(.fractionLength(0...2))))%)"
                    }.joined(separator: ", ")
                    details.append("Qismən: \(partialText).")
                }
                if !failures.isEmpty {
                    let failureText = failures.map { name, reason in
                        "\(name) (\(reason))"
                    }.joined(separator: "; ")
                    details.append("Uğursuz: \(failureText)")
                }
                notice = AppNotice(
                    title: "Bəzi hesablar hədəfə çatmadı",
                    message: details.joined(separator: " "),
                    kind: .error
                )
            }

            refreshAllUsage()
        }
    }

    private func consumeOnePercent(for profile: AccountProfile) async -> AccountConsumptionOutcome {
        if stopConsumptionRequested {
            consumptionStatus[profile.id] = "Dayandırıldı — sorğu göndərilmədi"
            return .stopped(profile)
        }
        consumptionStatus[profile.id] = "Başlanğıc limit ölçülür…"
        do {
            let result = try await codex.consumeFiveHourLimit(
                for: profile.id,
                known: profileIdentities,
                shouldStop: { self.stopConsumptionRequested },
                progress: { limits, count, increase in
                    for id in self.groups.duplicates(of: profile.id) { self.record(limits, for: id) }
                    self.consumptionStatus[profile.id] = "\(count) sorğu · +\(increase.formatted(.number.precision(.fractionLength(0...2))))% / 1%"
                }
            )
            let delta = result.actualIncrease.formatted(.number.precision(.fractionLength(0...2)))
            consumptionStatus[profile.id] = result.reachedTarget
                ? "Təsdiqləndi: +\(delta)% · \(result.workloadCount) sorğu"
                : "Hədəfə çatmadı: +\(delta)% · əməliyyat tamamlanmadı"
            return .completed(profile, result)
        } catch is CancellationError {
            consumptionStatus[profile.id] = "Dayandırıldı · son limit yuxarıda göstərilir"
            return .stopped(profile)
        } catch {
            let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            consumptionStatus[profile.id] = reason
            return .failed(profile, reason)
        }
    }

    func stopConsumption() {
        stopConsumptionRequested = true
    }

    func synchronizeCurrentAccount() {
        guard canMutateAccounts, !isSynchronizingCurrentAccount else { return }
        isSynchronizingCurrentAccount = true
        reloadUnavailableCredentials()
        do {
            switch try codex.synchronizeCurrentAccount(with: profileIdentities, preferred: activeProfileID) {
            case .matched(let profileID, let detectedEmail):
                guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { break }
                activeProfileID = profileID
                profiles[index].lastActivatedAt = Date()
                if profiles[index].accountLabel.isEmpty, let detectedEmail {
                    profiles[index].accountLabel = detectedEmail
                }
                credentialProfileIDs.insert(profileID)
                try persist()
                let profile = profiles[index]
                refreshUsage(for: profile)
                notice = AppNotice(
                    title: "Cari hesab sinxronlaşdırıldı",
                    message: "Codex-də açıq olan hesab “\(profile.name)” profilinə uyğundur və indi aktiv kimi göstərilir.",
                    kind: .information
                )
            case .notSaved(let detectedEmail):
                activeProfileID = nil
                detectedCurrentAccountLabel = detectedEmail ?? ""
                isAddingDetectedCurrentAccount = true
                isAddSheetPresented = true
            }
        } catch {
            show(error)
        }
        isSynchronizingCurrentAccount = false
    }

    func finishAddFlow() {
        detectedCurrentAccountLabel = ""
        isAddingDetectedCurrentAccount = false
    }

    func addCurrentAccount(name: String, label: String, description: String, colorHex: String) {
        guard canMutateAccounts else { return }
        do {
            var profile = makeProfile(name: name, label: label, description: description, colorHex: colorHex)
            profile.lastActivatedAt = Date()
            try add(profile, auth: codex.currentAuth(), activate: true)
            refreshUsage(for: profile)
            notice = AppNotice(title: "Hesab əlavə edildi", message: "Cari hesab Keychain-də saxlanıldı.", kind: .information)
        } catch { show(error) }
    }

    func addNewAccount(name: String, label: String, description: String, colorHex: String) {
        guard canMutateAccounts else { return }
        let profile = makeProfile(name: name, label: label, description: description, colorHex: colorHex)
        loginInProgress = true
        loginProfileID = profile.id
        loginBannerTitle = "Yeni hesab üçün girişi tamamlayın"
        loginBannerDetail = "Uğurlu brauzer girişindən sonra hesab yoxlanacaq."
        isBusy = true

        Task {
            do {
                let auth = try await codex.beginBrowserLogin(profileID: profile.id)
                try add(profile, auth: auth, activate: false)
                notice = AppNotice(title: "Giriş tamamlandı", message: "Hesab Keychain-də saxlanıldı.", kind: .information)
            } catch { show(error) }
            finishLogin(for: profile)
        }
    }

    private func add(_ profile: AccountProfile, auth: Data, activate: Bool) throws {
        try codex.addCredentials(auth, for: profile.id, existing: profileIdentities)
        let oldActive = activeProfileID
        if activate { activeProfileID = profile.id }
        profiles.append(profile)
        do { try persist() }
        catch {
            profiles.removeLast()
            activeProfileID = oldActive
            do { try codex.deleteCredentials(for: profile.id) }
            catch { throw CodexManagerError.recoveryRequired }
            throw error
        }
        loadCredential(for: profile.id)
    }

    func canRedeemResetCredit(for profile: AccountProfile) -> Bool {
        guard hasCredentials(profile), !requiresLogin(for: profile),
              case .loaded(let limits)? = usageByProfile[profile.id] else { return false }
        return limits.canRedeemResetCredit
    }

    func resetCreditCount(for profile: AccountProfile) -> Int? {
        switch usageByProfile[profile.id] {
        case .loaded(let limits)?, .stale(let limits, _)?: limits.resetCreditsAvailable
        default: nil
        }
    }

    func redeemResetCredit(for profile: AccountProfile) {
        guard canMutateAccounts, canRedeemResetCredit(for: profile) else { return }
        isBusy = true
        resettingProfileID = profile.id
        let attempt = UUID()
        Task {
            await stopBackgroundPoll()
            do {
                let outcome = try await codex.consumeResetCredit(
                    for: profile.id, known: profileIdentities, idempotencyKey: attempt
                )
                notice = switch outcome {
                case .reset, .alreadyRedeemed:
                    AppNotice(title: "Limit sıfırlandı", message: "“\(profile.name)” üçün sıfırlama krediti istifadə olundu.", kind: .information)
                case .nothingToReset:
                    AppNotice(title: "Sıfırlanacaq limit yoxdur", message: "Hazırda bu hesabın sıfırlanmağa uyğun limiti yoxdur. Kredit istifadə olunmadı.", kind: .information)
                case .noCredit:
                    AppNotice(title: "Sıfırlama krediti yoxdur", message: "Bu hesabda istifadə edilə bilən sıfırlama krediti qalmayıb.", kind: .error)
                }
            } catch { show(error) }
            resettingProfileID = nil
            isBusy = false
            refreshUsage(for: profile)
        }
    }

    func requestLoginRenewal(_ profile: AccountProfile) {
        guard canMutateAccounts else { return }
        reconcileActive()
        if codex.isCodexRunning, let actual = try? codex.activeIdentity(),
           profileIdentities[profile.id]?.matches(actual) == true {
            pendingLoginRenewal = profile
        } else {
            renewLogin(for: profile)
        }
    }

    func confirmPendingLoginRenewal() {
        guard let profile = pendingLoginRenewal else { return }
        pendingLoginRenewal = nil
        renewLogin(for: profile)
    }

    func cancelLogin() {
        codex.cancelLogin()
    }

    func requestActivation(_ profile: AccountProfile) {
        guard canMutateAccounts else { return }
        reconcileActive()
        guard profile.id != activeProfileID else { return }
        activate(profile)
    }

    func delete(_ profile: AccountProfile) {
        guard canMutateAccounts else { return }
        reconcileActive()
        guard profile.id != activeProfileID,
              let index = profiles.firstIndex(where: { $0.id == profile.id }) else {
            notice = AppNotice(title: "Aktiv hesab silinmədi", message: "Əvvəl başqa hesaba keçin.", kind: .error)
            return
        }
        profiles.remove(at: index)
        do { try persist() }
        catch {
            profiles.insert(profile, at: index)
            show(error)
            return
        }
        do { try codex.deleteCredentials(for: profile.id) }
        catch {
            profiles.insert(profile, at: index)
            do { try persist() }
            catch { storageAvailable = false }
            show(error)
            return
        }
        credentialProfileIDs.remove(profile.id)
        backgroundPoll?.cancel()
        profileIdentities.removeValue(forKey: profile.id)
        credentialErrors.removeValue(forKey: profile.id)
        usageByProfile.removeValue(forKey: profile.id)
        previousUsage.removeValue(forKey: profile.id)
        consumptionStatus.removeValue(forKey: profile.id)
    }

    @discardableResult
    func updateProfile(_ profile: AccountProfile, name: String, label: String, description: String, colorHex: String) -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard storageAvailable, !isBusy, !isStartingAllLimits, !cleanName.isEmpty,
              (ProfileColor(rawValue: colorHex) != nil || ProfileColor.isValid(hex: colorHex)),
              let index = profiles.firstIndex(where: { $0.id == profile.id }) else {
            return false
        }

        let previous = profiles[index]
        profiles[index].name = cleanName
        profiles[index].accountLabel = cleanLabel
        profiles[index].profileDescription = cleanDescription.isEmpty ? nil : cleanDescription
        profiles[index].colorHex = colorHex

        do {
            try persist()
            notice = AppNotice(
                title: "Profil yeniləndi",
                message: "“\(cleanName)” profilinin adı, e-poçtu, açıqlaması və rəngi saxlanıldı.",
                kind: .information
            )
            return true
        } catch {
            profiles[index] = previous
            show(error)
            return false
        }
    }

    func moveProfile(withID sourceID: UUID, to destinationID: UUID) {
        guard canMutateAccounts,
              let fromIndex = profiles.firstIndex(where: { $0.id == sourceID }),
              let toIndex = profiles.firstIndex(where: { $0.id == destinationID }),
              fromIndex != toIndex else { return }

        let item = profiles.remove(at: fromIndex)
        profiles.insert(item, at: toIndex)

        do {
            try persist()
        } catch {
            show(error)
        }
    }

    private var hasUsageRequestInFlight: Bool {
        usageByProfile.values.contains { state in
            if case .loading = state { return true }
            return false
        }
    }

    private func record(_ limits: AccountRateLimits, for profileID: UUID, silently: Bool = false) {
        if consumptionStatus[profileID] == AuthenticationMessage.loginRequired {
            consumptionStatus.removeValue(forKey: profileID)
        }
        usageByProfile[profileID] = .loaded(limits)
        previousUsage[profileID] = limits
        guard limits.plan != nil,
              let index = profiles.firstIndex(where: { $0.id == profileID }) else {
            return
        }

        let previous = profiles[index]
        profiles[index].recordPlan(limits.planType, observedAt: limits.fetchedAt)
        guard previous != profiles[index] else { return }
        do { try persist() }
        catch {
            profiles[index] = previous
            if !silently { show(error) }
        }
    }

    private func activate(_ profile: AccountProfile) {
        isBusy = true
        Task {
            await stopBackgroundPoll()
            do {
                try await codex.activate(profileID: profile.id, known: profileIdentities)
                activeProfileID = profile.id
                if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
                    profiles[index].lastActivatedAt = Date()
                }
                try persist()
            } catch {
                reconcileActive()
                show(error)
            }
            isBusy = false
        }
    }

    private func renewLogin(for profile: AccountProfile, repair: Bool = false) {
        guard canMutateAccounts else { return }
        loginInProgress = true
        loginProfileID = profile.id
        loginBannerTitle = "“\(profile.name)” üçün girişi yeniləyin"
        loginBannerDetail = "Brauzerdə bu profilin hesabına və workspace-inə daxil olun."
        isBusy = true

        Task {
            await stopBackgroundPoll()
            do {
                let auth = try await codex.beginBrowserLogin(profileID: profile.id)
                if repair {
                    try codex.repairDuplicate(
                        profileID: profile.id, expectedEmail: profile.accountLabel,
                        with: auth, known: profileIdentities
                    )
                    usageByProfile[profile.id] = nil
                    previousUsage[profile.id] = nil
                    consumptionStatus[profile.id] = nil
                } else {
                    try await codex.renew(profileID: profile.id, with: auth, known: profileIdentities)
                }
                loadCredential(for: profile.id)
                notice = AppNotice(title: "Giriş yeniləndi", message: "Profilin hesabı və workspace-i təsdiqləndi.", kind: .information)
            } catch { show(error) }
            reconcileActive()
            finishLogin(for: profile)
        }
    }

    private func finishLogin(for profile: AccountProfile) {
        loginInProgress = false
        loginProfileID = nil
        isBusy = false
        refreshUsage(for: profile)
    }

    private func makeProfile(name: String, label: String, description: String, colorHex: String) -> AccountProfile {
        let cleanDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return AccountProfile(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            accountLabel: label.trimmingCharacters(in: .whitespacesAndNewlines),
            profileDescription: cleanDescription.isEmpty ? nil : cleanDescription,
            colorHex: colorHex
        )
    }

    private func load() {
        do {
            storeLock = try store.lock()
            let state = try store.load()
            profiles = state.profiles
            preferredActiveProfileID = state.activeProfileID
            activeProfileID = state.activeProfileID
            for profile in profiles { loadCredential(for: profile.id, silently: true) }
            reconcileActive()
        } catch {
            storageAvailable = false
            show(error)
        }
    }

    private func reloadUnavailableCredentials(silently: Bool = false) {
        for profile in profiles where profileIdentities[profile.id] == nil {
            loadCredential(for: profile.id, silently: silently)
        }
    }

    private func loadCredential(for id: UUID, silently: Bool = false) {
        do {
            if let identity = try codex.identity(for: id, silently: silently) {
                profileIdentities[id] = identity
                credentialProfileIDs.insert(id)
                credentialErrors[id] = nil
            } else {
                credentialProfileIDs.remove(id)
                profileIdentities[id] = nil
                credentialErrors[id] = nil
            }
        } catch {
            credentialProfileIDs.remove(id)
            profileIdentities[id] = nil
            credentialErrors[id] = error.localizedDescription
        }
    }

    private func reconcileActive() {
        guard let identity = try? codex.activeIdentity() else { activeProfileID = nil; return }
        let matches = profiles.filter { profileIdentities[$0.id]?.matches(identity) == true }
        let matchingLabels = matches.filter { profile in
            identity.email?.caseInsensitiveCompare(profile.accountLabel) == .orderedSame
        }
        let candidates = matchingLabels.isEmpty ? matches : matchingLabels
        if candidates.contains(where: { $0.id == activeProfileID }) { return }
        activeProfileID = candidates.first?.id
    }

    private func persist() throws {
        guard !isPreviewMode else { return }
        let savedID = activeProfileID ?? preferredActiveProfileID.flatMap { id in
            profiles.contains { $0.id == id } ? id : nil
        }
        try store.save(PersistedState(profiles: profiles, activeProfileID: savedID))
        preferredActiveProfileID = savedID
    }

    private func show(_ error: Error) {
        notice = AppNotice(
            title: "Əməliyyat tamamlanmadı",
            message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
            kind: .error
        )
    }
}
