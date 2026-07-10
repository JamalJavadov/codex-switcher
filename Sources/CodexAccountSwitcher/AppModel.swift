import Foundation

@MainActor
final class AppModel: ObservableObject {
    static let maximumProfiles = 10

    @Published private(set) var profiles: [AccountProfile] = []
    @Published private(set) var activeProfileID: UUID?
    @Published var isAddSheetPresented = false
    @Published var isBusy = false
    @Published var loginInProgress = false
    @Published private(set) var loginProfileID: UUID?
    @Published private(set) var loginBannerTitle = "Brauzerdə girişi tamamlayın"
    @Published private(set) var loginBannerDetail = "OpenAI giriş pəncərəsi bağlandıqdan sonra profil avtomatik əlavə ediləcək."
    @Published var notice: AppNotice?
    @Published var pendingActivation: AccountProfile?
    @Published var pendingLoginRenewal: AccountProfile?
    @Published private(set) var credentialProfileIDs: Set<UUID> = []
    @Published private(set) var usageByProfile: [UUID: UsageLoadState] = [:]
    @Published private(set) var isRefreshingUsage = false
    @Published private(set) var isPreviewMode = false

    private let store: ProfileStore
    private let codex: CodexManager

    init(store: ProfileStore = ProfileStore()) {
        self.store = store
        self.codex = CodexManager(profileStore: store)
        // Qəfil bağlanmadan sonra müvəqqəti auth.json nüsxəsi diskdə qalmasın.
        store.clearTemporaryDirectories()
        if ProcessInfo.processInfo.environment["CODEX_SWITCHER_PREVIEW_DATA"] == "1" {
            isPreviewMode = true
            let now = Date()
            let personal = AccountProfile(
                name: "Şəxsi hesab",
                accountLabel: "personal@example.com",
                colorHex: ProfileColor.blue.rawValue,
                lastActivatedAt: now
            )
            let work = AccountProfile(
                name: "İş hesabı",
                accountLabel: "work@example.com",
                colorHex: ProfileColor.violet.rawValue
            )
            let projects = AccountProfile(
                name: "Layihələr",
                accountLabel: "projects@example.com",
                colorHex: ProfileColor.green.rawValue
            )
            profiles = [personal, work, projects]
            activeProfileID = personal.id
            credentialProfileIDs = Set(profiles.map(\.id))
            usageByProfile[personal.id] = .loaded(AccountRateLimits(
                primary: RateLimitWindow(usedPercent: 34, windowDurationMins: 300, resetsAt: now.addingTimeInterval(7_200).timeIntervalSince1970),
                secondary: RateLimitWindow(usedPercent: 72, windowDurationMins: 10_080, resetsAt: now.addingTimeInterval(259_200).timeIntervalSince1970),
                planType: "plus",
                fetchedAt: now
            ))
            usageByProfile[work.id] = .loaded(AccountRateLimits(
                primary: RateLimitWindow(usedPercent: 81, windowDurationMins: 300, resetsAt: now.addingTimeInterval(3_600).timeIntervalSince1970),
                secondary: RateLimitWindow(usedPercent: 28, windowDurationMins: 10_080, resetsAt: now.addingTimeInterval(432_000).timeIntervalSince1970),
                planType: "plus",
                fetchedAt: now
            ))
            usageByProfile[projects.id] = .loaded(AccountRateLimits(
                primary: RateLimitWindow(usedPercent: 12, windowDurationMins: 300, resetsAt: now.addingTimeInterval(10_800).timeIntervalSince1970),
                secondary: RateLimitWindow(usedPercent: 46, windowDurationMins: 10_080, resetsAt: now.addingTimeInterval(345_600).timeIntervalSince1970),
                planType: "plus",
                fetchedAt: now
            ))
            return
        }
        load()
    }

    func hasCredentials(_ profile: AccountProfile) -> Bool {
        credentialProfileIDs.contains(profile.id)
    }

    func usageState(for profile: AccountProfile) -> UsageLoadState? {
        usageByProfile[profile.id]
    }

    func refreshAllUsage() {
        guard !isPreviewMode, !isRefreshingUsage, !hasUsageRequestInFlight, !profiles.isEmpty else { return }
        isRefreshingUsage = true
        let snapshot = profiles
        snapshot.forEach { usageByProfile[$0.id] = .loading }

        Task {
            for profile in snapshot {
                guard hasCredentials(profile) else {
                    usageByProfile[profile.id] = .unavailable("Giriş məlumatı tapılmadı")
                    continue
                }
                do {
                    usageByProfile[profile.id] = .loaded(try await codex.fetchRateLimits(for: profile.id))
                } catch {
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    usageByProfile[profile.id] = .unavailable(message)
                }
            }
            isRefreshingUsage = false
        }
    }

    func refreshUsage(for profile: AccountProfile) {
        guard !isPreviewMode, !isRefreshingUsage, !hasUsageRequestInFlight else { return }
        usageByProfile[profile.id] = .loading
        Task {
            do {
                usageByProfile[profile.id] = .loaded(try await codex.fetchRateLimits(for: profile.id))
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                usageByProfile[profile.id] = .unavailable(message)
            }
        }
    }

    func addCurrentAccount(name: String, label: String, colorHex: String) {
        guard canAddProfile else { return }
        isBusy = true
        do {
            var profile = makeProfile(name: name, label: label, colorHex: colorHex)
            try codex.importCurrentAuth(for: profile.id)
            if activeProfileID == nil {
                profile.lastActivatedAt = Date()
                activeProfileID = profile.id
            }
            profiles.append(profile)
            credentialProfileIDs.insert(profile.id)
            try persist()
            refreshUsage(for: profile)
            notice = AppNotice(
                title: "Hesab əlavə edildi",
                message: "Cari Codex hesabı “\(profile.name)” profili kimi Keychain-də təhlükəsiz saxlanıldı.",
                kind: .information
            )
        } catch {
            show(error)
        }
        isBusy = false
    }

    func addNewAccount(name: String, label: String, colorHex: String) {
        guard canAddProfile else { return }
        let profile = makeProfile(name: name, label: label, colorHex: colorHex)
        loginInProgress = true
        loginProfileID = profile.id
        loginBannerTitle = "Yeni hesab üçün girişi tamamlayın"
        loginBannerDetail = "OpenAI giriş pəncərəsi bağlandıqdan sonra profil avtomatik əlavə ediləcək."
        isBusy = true

        Task {
            do {
                try await codex.beginBrowserLogin(profileID: profile.id)
                profiles.append(profile)
                credentialProfileIDs.insert(profile.id)
                try persist()
                refreshUsage(for: profile)
                notice = AppNotice(
                    title: "Giriş tamamlandı",
                    message: "“\(profile.name)” hesabı əlavə edildi. İndi onu aktivləşdirə bilərsiniz.",
                    kind: .information
                )
            } catch {
                show(error)
            }
            loginInProgress = false
            loginProfileID = nil
            isBusy = false
        }
    }

    func requestLoginRenewal(_ profile: AccountProfile) {
        guard !isBusy else { return }
        if profile.id == activeProfileID && codex.isCodexRunning {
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
        guard profile.id != activeProfileID, !isBusy else { return }
        if codex.isCodexRunning {
            pendingActivation = profile
        } else {
            activate(profile)
        }
    }

    func confirmPendingActivation() {
        guard let profile = pendingActivation else { return }
        pendingActivation = nil
        activate(profile)
    }

    func delete(_ profile: AccountProfile) {
        guard !isBusy else { return }
        guard profile.id != activeProfileID else {
            notice = AppNotice(
                title: "Aktiv hesab silinmədi",
                message: "Əvvəl başqa hesaba keçin, sonra bu profili silin.",
                kind: .error
            )
            return
        }
        do {
            try codex.deleteCredentials(for: profile.id)
            profiles.removeAll { $0.id == profile.id }
            credentialProfileIDs.remove(profile.id)
            usageByProfile.removeValue(forKey: profile.id)
            try persist()
        } catch {
            show(error)
        }
    }

    private var canAddProfile: Bool {
        guard profiles.count < Self.maximumProfiles else {
            notice = AppNotice(
                title: "Profil limiti doludur",
                message: "Bu versiyada ən çox 10 Codex hesabı saxlamaq mümkündür.",
                kind: .error
            )
            return false
        }
        return true
    }

    private var hasUsageRequestInFlight: Bool {
        usageByProfile.values.contains { state in
            if case .loading = state { return true }
            return false
        }
    }

    private func activate(_ profile: AccountProfile) {
        // İlk əlavə edilən profil yeni brauzer girişi ola bilər. Mövcud, hələ
        // adlandırılmamış Codex hesabını itirməmək üçün keçiddən əvvəl onu da
        // avtomatik profil kimi Keychain-ə çəkirik.
        if activeProfileID == nil {
            guard profiles.count < Self.maximumProfiles else {
                notice = AppNotice(
                    title: "Cari hesab qorunmadı",
                    message: "Profil limiti doludur. Cari hesabı itirməmək üçün bir profili silib yenidən sınayın.",
                    kind: .error
                )
                return
            }
            let previous = AccountProfile(
                name: "Əvvəlki aktiv hesab",
                accountLabel: "Avtomatik qorunmuş profil",
                colorHex: ProfileColor.cyan.rawValue,
                lastActivatedAt: Date()
            )
            if (try? codex.importCurrentAuth(for: previous.id)) != nil {
                profiles.append(previous)
                credentialProfileIDs.insert(previous.id)
                activeProfileID = previous.id
                try? persist()
            }
        }

        isBusy = true
        Task {
            do {
                try await codex.activate(profileID: profile.id, currentProfileID: activeProfileID)
                activeProfileID = profile.id
                if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
                    profiles[index].lastActivatedAt = Date()
                }
                try persist()
                refreshAllUsage()
            } catch {
                show(error)
            }
            isBusy = false
        }
    }

    private func renewLogin(for profile: AccountProfile) {
        let shouldRestartCodex = profile.id == activeProfileID
        loginInProgress = true
        loginProfileID = profile.id
        loginBannerTitle = "“\(profile.name)” üçün girişi yeniləyin"
        loginBannerDetail = "Brauzerdə həmin OpenAI hesabına daxil olun. Köhnə profil yalnız uğurlu girişdən sonra yenilənəcək."
        isBusy = true

        Task {
            do {
                try await codex.beginBrowserLogin(profileID: profile.id)
                credentialProfileIDs.insert(profile.id)
                var restartMessage = ""
                if shouldRestartCodex {
                    do {
                        try await codex.restartUsingStoredProfile(profile.id)
                        restartMessage = " Codex yenilənmiş girişlə yenidən açıldı."
                    } catch {
                        restartMessage = " Yeni giriş saxlanıldı, lakin Codex avtomatik yenidən açıla bilmədi; onu əl ilə yenidən başladın."
                    }
                }
                refreshUsage(for: profile)
                notice = AppNotice(
                    title: "Giriş yeniləndi",
                    message: "“\(profile.name)” profilinin autentifikasiya məlumatı uğurla yeniləndi.\(restartMessage)",
                    kind: .information
                )
            } catch {
                show(error)
            }
            loginInProgress = false
            loginProfileID = nil
            isBusy = false
        }
    }

    private func makeProfile(name: String, label: String, colorHex: String) -> AccountProfile {
        AccountProfile(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            accountLabel: label.trimmingCharacters(in: .whitespacesAndNewlines),
            colorHex: colorHex
        )
    }

    private func load() {
        do {
            let state = try store.load()
            profiles = state.profiles
            activeProfileID = state.activeProfileID
            credentialProfileIDs = Set(profiles.lazy.filter { self.codex.hasCredentials(for: $0.id) }.map(\.id))
        } catch {
            show(error)
        }
    }

    private func persist() throws {
        try store.save(PersistedState(profiles: profiles, activeProfileID: activeProfileID))
    }

    private func show(_ error: Error) {
        notice = AppNotice(
            title: "Əməliyyat tamamlanmadı",
            message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
            kind: .error
        )
    }
}
