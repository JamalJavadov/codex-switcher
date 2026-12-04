import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isLimitStartConfirmationPresented = false
    @State private var draggedProfileID: UUID?
    @State private var dropTargetProfileID: UUID?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "0B1020"), Color(hex: "121A2B")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Circle()
                .fill(Color(hex: "4F7CFF").opacity(0.14))
                .frame(width: 430, height: 430)
                .blur(radius: 80)
                .offset(x: 360, y: -260)

            VStack(spacing: 0) {
                header
                Divider().overlay(Color.white.opacity(0.08))
                content
            }

            if model.isBusy && !model.loginInProgress {
                busyOverlay
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.isAddSheetPresented) {
            AddProfileView(
                initialLabel: model.detectedCurrentAccountLabel,
                isDetectedCurrentAccount: model.isAddingDetectedCurrentAccount
            )
                .environmentObject(model)
        }
        .sheet(item: $model.editingProfile) { profile in
            EditProfileView(profile: profile)
                .environmentObject(model)
        }
        .alert(item: $model.notice) { notice in
            Alert(
                title: Text(notice.title),
                message: Text(notice.message),
                dismissButton: .default(Text("Oldu"))
            )
        }
        .confirmationDialog(
            "5 saatlıq limitdən +1 faiz-bənd istifadə",
            isPresented: $isLimitStartConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Yalnız aktiv hesabda istifadə et") {
                model.useOnePercent(onlyActive: true)
            }
            .disabled(model.activeProfileID == nil)
            Button("Bütün fərqli workspace-lərdə istifadə et", role: .destructive) {
                model.useOnePercent(onlyActive: false)
            }
            Button("Ləğv et", role: .cancel) {}
        } message: {
            Text("Bu əməliyyat model sorğuları göndərir və 1 faiz-bəndi aşa bilər. Toplu seçim hər workspace üçün bir profil işlədir. Hər profildə ən çox 12 sorğu və növbəti sorğuya başlamaq üçün 10 dəqiqəlik büdcə var. Altı sorğudan sonra artım ölçülməzsə, əməliyyat dayanır. Başqa Codex işləri də müşahidə olunan artıma təsir edə bilər.")
        }
        .confirmationDialog(
            "Aktiv hesabın girişi yenilənəcək",
            isPresented: Binding(
                get: { model.pendingLoginRenewal != nil },
                set: { if !$0 { model.pendingLoginRenewal = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Girişi yenilə və Codex-i yenidən aç") {
                model.confirmPendingLoginRenewal()
            }
            Button("Ləğv et", role: .cancel) {
                model.pendingLoginRenewal = nil
            }
        } message: {
            Text("Brauzer girişi uğurla tamamlandıqdan sonra yeni tokenin dərhal tətbiqi üçün Codex bağlanıb yenidən açılacaq. Yarımçıq işinizi saxlayın.")
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            AppBrand.icon
                .frame(width: 50, height: 50)

            VStack(alignment: .leading, spacing: 3) {
                Text("Codex Account Switcher")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                Link(AppBrand.credit, destination: AppBrand.website)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "91AEFF"))
                    .lineLimit(1)
            }

            Spacer()

            Button {
                model.refreshAllUsage(retryCredentials: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.bordered)
            .help("Bütün limitləri yenilə")
            .disabled(!model.canMutateAccounts || model.isRefreshingUsage || model.profiles.isEmpty)

            Button {
                isLimitStartConfirmationPresented = true
            } label: {
                if model.isStartingAllLimits {
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.small)
                        Text(model.limitStartProgressText)
                            .lineLimit(1)
                    }
                } else {
                    Label("1% istifadə et", systemImage: "gauge.with.dots.needle.33percent")
                        .fontWeight(.medium)
                }
            }
            .buttonStyle(.bordered)
            .help("Bütün əlçatan hesablarda 5 saatlıq istifadə ən azı +1 faiz-bənd artanadək davam et")
            .disabled(
                model.profiles.isEmpty || !model.canMutateAccounts || model.isRefreshingUsage
            )

            if model.isStartingAllLimits {
                Button(model.stopConsumptionRequested ? "Dayanır…" : "Dayandır") {
                    model.stopConsumption()
                }
                .disabled(model.stopConsumptionRequested)
                .help("Hazırkı sorğunun ölçülməsi bitəndən sonra yeni sorğu göndərmə")
            }

            Button {
                model.synchronizeCurrentAccount()
            } label: {
                if model.isSynchronizingCurrentAccount {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 20, height: 20)
                } else {
                    Label("Sinxronlaşdır", systemImage: "arrow.triangle.2.circlepath")
                        .fontWeight(.medium)
                }
            }
            .buttonStyle(.bordered)
            .help("Codex-də hazırda açıq olan hesabı tap və profillərlə sinxronlaşdır")
            .disabled(!model.canMutateAccounts || model.isSynchronizingCurrentAccount)

            Button {
                model.isAddSheetPresented = true
            } label: {
                Label("Hesab əlavə et", systemImage: "plus")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(hex: "4F7CFF"))
            .disabled(!model.canMutateAccounts)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
    }

    @ViewBuilder
    private var content: some View {
        if model.profiles.isEmpty {
            emptyState
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "square.grid.2x2.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 18)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hesablar")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Sıranı dəyişmək üçün blokları sürükləyib buraxın (Drag & Drop)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }

                        Spacer()

                        Text("\(model.profiles.count) hesab")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.055), in: Capsule())
                    }
                    .padding(.horizontal, 2)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 330), spacing: 16)],
                        spacing: 16
                    ) {
                        ForEach(model.profiles) { profile in
                            ProfileCard(profile: profile)
                                .environmentObject(model)
                                .opacity(draggedProfileID == profile.id ? 0.35 : 1.0)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18)
                                        .stroke(
                                            dropTargetProfileID == profile.id && draggedProfileID != profile.id
                                                ? Color(hex: profile.colorHex).opacity(0.95)
                                                : Color.clear,
                                            lineWidth: 3
                                        )
                                )
                                .scaleEffect(dropTargetProfileID == profile.id && draggedProfileID != profile.id ? 1.02 : 1.0)
                                .animation(.spring(response: 0.25, dampingFraction: 0.75), value: dropTargetProfileID)
                                .draggable(profile.id.uuidString) {
                                    dragPreview(for: profile)
                                }
                                .dropDestination(for: String.self) { items, location in
                                    guard let first = items.first,
                                          let sourceID = UUID(uuidString: first),
                                          sourceID != profile.id else {
                                        dropTargetProfileID = nil
                                        draggedProfileID = nil
                                        return false
                                    }
                                    withAnimation(.easeInOut(duration: 0.22)) {
                                        model.moveProfile(withID: sourceID, to: profile.id)
                                    }
                                    dropTargetProfileID = nil
                                    draggedProfileID = nil
                                    return true
                                } isTargeted: { isTargeted in
                                    if isTargeted {
                                        dropTargetProfileID = profile.id
                                    } else if dropTargetProfileID == profile.id {
                                        dropTargetProfileID = nil
                                    }
                                }
                        }
                    }
                }
                .padding(28)
            }
            .overlay(alignment: .bottom) {
                if model.loginInProgress { loginBanner }
            }
        }
    }

    private func dragPreview(for profile: AccountProfile) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color(hex: profile.colorHex).opacity(0.35))
                Text(profile.name.prefix(1).uppercased())
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text(profile.accountLabel.isEmpty ? "Codex hesabı" : profile.accountLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(hex: "121A2B"), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: profile.colorHex), lineWidth: 1.5))
    }

    private var profileSections: [ProfileSection] {
        ProfileSectionKind.allCases.compactMap { kind in
            let profiles = model.profiles.filter { profile in
                kind.includes(model.plan(for: profile))
            }
            return profiles.isEmpty ? nil : ProfileSection(kind: kind, profiles: profiles)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(Color(hex: "7297FF"))
                .symbolRenderingMode(.hierarchical)
            VStack(spacing: 7) {
                Text("İlk Codex hesabınızı əlavə edin")
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                Text("Cari hesabı idxal edin və ya rəsmi brauzer girişi ilə yeni hesab qoşun.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Başla") {
                model.isAddSheetPresented = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Color(hex: "4F7CFF"))
            Spacer()
            securityNote
        }
        .padding(32)
    }

    private var securityNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(Color(hex: "22C55E"))
            Text("Giriş məlumatları yalnız bu Mac-in Keychain yaddaşında saxlanılır.")
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
    }

    private var busyOverlay: some View {
        ZStack {
            Color.black.opacity(0.34).ignoresSafeArea()
            VStack(spacing: 13) {
                ProgressView().controlSize(.large)
                Text("Hesab dəyişdirilir…")
                    .font(.system(size: 14, weight: .medium))
            }
            .padding(26)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private var loginBanner: some View {
        HStack(spacing: 12) {
            ProgressView()
            VStack(alignment: .leading, spacing: 2) {
                Text(model.loginBannerTitle)
                    .font(.system(size: 13, weight: .semibold))
                Text(model.loginBannerDetail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Ləğv et") { model.cancelLogin() }
                .buttonStyle(.borderless)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(20)
    }
}

private struct ProfileCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var isDeleteConfirmationPresented = false
    @State private var isRepairConfirmationPresented = false
    @State private var isResetConfirmationPresented = false
    let profile: AccountProfile

    private var isActive: Bool { model.activeProfileID == profile.id }

    private static let addedDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "az_AZ")
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Capsule()
                .fill(Color(hex: profile.colorHex))
                .frame(height: 3.5)

            HStack(alignment: .top, spacing: 13) {
                ZStack {
                    Circle()
                        .fill(Color(hex: profile.colorHex).opacity(0.30))
                        .overlay(
                            Circle()
                                .stroke(Color(hex: profile.colorHex).opacity(0.85), lineWidth: 1.5)
                        )
                    Text(profile.name.prefix(1).uppercased())
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(profile.name)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1)
                        if isActive {
                            Text("AKTİV")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color(hex: "6EE7A2"))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color(hex: "22C55E").opacity(0.14), in: Capsule())
                        }
                    }
                    HStack(spacing: 8) {
                        Text(profile.accountLabel.isEmpty ? "Codex hesabı" : profile.accountLabel)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .textSelection(.enabled)
                            .help(profile.accountLabel)

                        CopyTextButton(text: profile.accountLabel, title: "E-poçtu kopyala")

                        planBadge
                            .layoutPriority(1)
                    }

                    Label(ageSummary, systemImage: "calendar.badge.clock")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .help("Əlavə olunub: \(Self.addedDateFormatter.string(from: profile.createdAt))")
                        .accessibilityLabel(
                            "\(ageSummary). Əlavə olunma tarixi: \(Self.addedDateFormatter.string(from: profile.createdAt))"
                        )
                }

                Spacer()

                HStack(spacing: 2) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 24, height: 26)
                        .help("Sıranı dəyişmək üçün sürükləyin")

                    Button {
                        model.editingProfile = profile
                    } label: {
                        Image(systemName: "pencil")
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Profilin adını, e-poçtunu, açıqlamasını və rəngini redaktə et")
                    .disabled(!model.canMutateAccounts)

                    Button {
                        isDeleteConfirmationPresented = true
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Profili sil")
                    .disabled(isActive || !model.canMutateAccounts)
                }
            }

            if let relationship = model.profileRelationship(profile.id) {
                Label(relationship, systemImage: "person.2")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
                    .help("Eyni hesabın kartları eyni limiti göstərir. Ortaq workspace-də kredit bölgüsü plandan asılıdır.")
            }

            if model.emailDiffers(for: profile) {
                HStack {
                    Label("Kartdakı e-poçt saxlanmış girişdən fərqlənir", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    if model.canRepairDuplicate(profile) {
                        Button("Dublikat girişi düzəlt") { isRepairConfirmationPresented = true }
                            .disabled(!model.canMutateAccounts)
                    }
                }
            }

            ProfileDescriptionView(profile: profile)
                .environmentObject(model)

            if model.requiresLogin(for: profile) {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.orange)
                        Text("Token müddəti bitib · Giriş tələb olunur")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.orange)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))

                    Button {
                        model.requestLoginRenewal(profile)
                    } label: {
                        HStack(spacing: 9) {
                            if model.loginProfileID == profile.id {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Brauzer girişi gözlənilir…")
                                    .font(.system(size: 14, weight: .bold))
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 15, weight: .bold))
                                Text("GİRİŞİ YENİLƏ")
                                    .font(.system(size: 14, weight: .bold))
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: profile.colorHex))
                    .disabled(!model.canMutateAccounts)
                    .help("Bu profil üçün OpenAI girişini yenidən aç")
                }
                .padding(.top, 4)
            } else {
                RateLimitsView(profile: profile)
                    .environmentObject(model)

                if let status = model.consumptionStatus[profile.id] {
                    Text(status == AuthenticationMessage.loginRequired ? status : "1% əməliyyatı: \(status)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }

                HStack {
                    ViewThatFits(in: .horizontal) {
                        Label("Keychain-də qorunur", systemImage: "lock.fill")
                            .fixedSize()
                        Image(systemName: "lock.fill")
                            .help("Keychain-də qorunur")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                    Spacer(minLength: 4)

                    Button {
                        model.requestLoginRenewal(profile)
                    } label: {
                        if model.loginProfileID == profile.id {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Girişi yenilə", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(.bordered)
                    .help("Bu profil üçün OpenAI girişini yenidən aç")
                    .disabled(!model.canMutateAccounts)

                    Button {
                        isResetConfirmationPresented = true
                    } label: {
                        if model.resettingProfileID == profile.id {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.counterclockwise.circle")
                                if let count = model.resetCreditCount(for: profile), count > 0 {
                                    Text("\(count)").monospacedDigit()
                                }
                            }
                            .accessibilityLabel(resetButtonTitle)
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(model.canRedeemResetCredit(for: profile) ? Color(hex: "22C55E") : nil)
                    .help(
                        model.canRedeemResetCredit(for: profile)
                            ? "Həftəlik sıfırlama: kredit istifadə edib bu hesabın limitlərini sıfırla"
                            : "Bu hesabda istifadə edilə bilən həftəlik sıfırlama krediti yoxdur"
                    )
                    .disabled(!model.canMutateAccounts || !model.canRedeemResetCredit(for: profile))

                    Button(isActive ? "Hazırda aktivdir" : model.sharesActiveLogin(profile) ? "Eyni giriş aktivdir" : "Bu hesaba keç") {
                        model.requestActivation(profile)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isActive ? Color.white.opacity(0.10) : Color(hex: profile.colorHex))
                    .help("Hesabı yoxlayır, Codex-in normal bağlanmasını gözləyir və seçilmiş hesabla yenidən açır.")
                    .disabled(
                        isActive || model.sharesActiveLogin(profile) || !model.canMutateAccounts || !model.hasCredentials(profile)
                    )
                }
            }

        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: profile.colorHex).opacity(isActive ? 0.32 : 0.20),
                            Color(hex: profile.colorHex).opacity(0.08),
                            Color.black.opacity(0.42)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(
                            isActive
                                ? Color(hex: profile.colorHex).opacity(0.95)
                                : Color(hex: profile.colorHex).opacity(0.55),
                            lineWidth: isActive ? 2 : 1.5
                        )
                )
        )
        .shadow(
            color: Color(hex: profile.colorHex).opacity(isActive ? 0.40 : 0.18),
            radius: isActive ? 14 : 7,
            x: 0,
            y: 4
        )
        .confirmationDialog(
            "“\(profile.name)” üçün limit sıfırlansın?",
            isPresented: $isResetConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Sıfırlama kreditini istifadə et") { model.redeemResetCredit(for: profile) }
            Button("Ləğv et", role: .cancel) {}
        } message: {
            Text("Bir həftəlik sıfırlama krediti istifadə olunacaq və bu geri qaytarılmır. Sıfırlanmağa uyğun limit yoxdursa, kredit xərclənmir.")
        }
        .confirmationDialog("Dublikat girişi düzəlt", isPresented: $isRepairConfirmationPresented) {
            Button("Bu kartın e-poçtu ilə giriş et") { model.repairDuplicate(profile) }
            Button("Ləğv et", role: .cancel) {}
        } message: {
            Text("Brauzerdə \(profile.accountLabel) hesabını seçin. Yalnız bu profilin saxlanmış girişi dəyişəcək.")
        }
        .confirmationDialog(
            "“\(profile.name)” profili silinsin?",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Profili sil", role: .destructive) {
                model.delete(profile)
            }
            Button("Ləğv et", role: .cancel) {}
        } message: {
            Text("Bu profilin saxlanmış giriş məlumatı Keychain-dən silinəcək.")
        }
    }

    @ViewBuilder
    private var planBadge: some View {
        if let plan = model.plan(for: profile) {
            AccountPlanBadge(plan: plan)
        } else {
            switch model.usageState(for: profile) {
            case .loading:
                PlanAvailabilityBadge(title: "Plan yoxlanılır", isLoading: true)
            case .loaded, .stale, .unavailable, nil:
                PlanAvailabilityBadge(title: "Plan məlum deyil", isLoading: false)
            }
        }
    }

    private var ageSummary: String {
        var parts = [dayLabel(profile.daysInSystem(), todayText: "Bu gün əlavə edilib", suffix: "gündür sistemdə")]
        if let plan = model.plan(for: profile),
           let planDays = profile.daysOnCurrentPlan() {
            parts.append(dayLabel(planDays, todayText: "\(plan.displayName) planı bu gün başlayıb", suffix: "gündür \(plan.displayName)"))
        }
        return parts.joined(separator: " · ")
    }

    private var resetButtonTitle: String {
        if let count = model.resetCreditCount(for: profile), count > 0 { return "Sıfırla (\(count))" }
        return "Sıfırla"
    }

    private func dayLabel(_ days: Int, todayText: String, suffix: String) -> String {
        days == 0 ? todayText : "\(days) \(suffix)"
    }
}

private enum ProfileSectionKind: Int, CaseIterable {
    case premium
    case other
    case free

    func includes(_ plan: AccountPlan?) -> Bool {
        switch (self, plan) {
        case (.premium, .some(.plus)), (.premium, .some(.pro)):
            true
        case (.free, .some(.free)):
            true
        case (.other, .some(.other)), (.other, nil):
            true
        default:
            false
        }
    }

    var title: String {
        switch self {
        case .premium: "Plus və Pro hesablar"
        case .other: "Digər planlar"
        case .free: "Free hesablar"
        }
    }

    var subtitle: String {
        switch self {
        case .premium: "Ödənişli planlar yuxarıda göstərilir"
        case .other: "Planı fərqli olan və ya hələ yoxlanılan hesablar"
        case .free: "Pulsuz planlar aşağıda toplanır"
        }
    }

    var symbolName: String {
        switch self {
        case .premium: "sparkles"
        case .other: "person.2.fill"
        case .free: "person.fill"
        }
    }
}

private struct ProfileSection: Identifiable {
    let kind: ProfileSectionKind
    let profiles: [AccountProfile]

    var id: Int { kind.rawValue }
}

private struct ProfileSectionHeader: View {
    let section: ProfileSection

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: section.kind.symbolName)
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(section.kind.title)
                    .font(.system(size: 13, weight: .semibold))
                Text(section.kind.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Text("\(section.profiles.count) hesab")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.055), in: Capsule())
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AccountPlanBadge: View {
    let plan: AccountPlan

    private var tint: Color {
        switch plan {
        case .free:
            Color.white.opacity(0.72)
        case .plus:
            Color(hex: "7297FF")
        case .pro:
            Color(hex: "FBBF24")
        case .other:
            Color(hex: "67E8F9")
        }
    }

    private var symbolName: String {
        switch plan {
        case .free: "person.fill"
        case .plus: "sparkles"
        case .pro: "crown.fill"
        case .other: "person.2.fill"
        }
    }

    var body: some View {
        Label(plan.displayName, systemImage: symbolName)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.13), in: Capsule())
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("Hesab planı: \(plan.displayName)")
    }
}

private struct PlanAvailabilityBadge: View {
    let title: String
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 4) {
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: "questionmark.circle")
            }
            Text(title)
        }
        .font(.system(size: 9.5, weight: .medium))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.white.opacity(0.05), in: Capsule())
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isLoading ? "Hesab planı yoxlanılır" : "Hesab planı məlum deyil")
    }
}

private struct RateLimitsView: View {
    @EnvironmentObject private var model: AppModel
    let profile: AccountProfile

    var body: some View {
        Group {
            switch model.usageState(for: profile) {
            case .loaded(let limits):
                limitRows(limits)
            case .stale(let limits, let message):
                VStack(spacing: 8) {
                    limitRows(limits)
                    unavailableRow("Son ölçmə: \(limits.fetchedAt.formatted(date: .omitted, time: .shortened)) · \(message)")
                }
            case .loading:
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small)
                    Text("Limitlər yenilənir…")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .font(.system(size: 11))
            case .unavailable(let message):
                unavailableRow(message)
            case nil:
                unavailableRow("Limitləri göstərmək üçün yeniləyin")
            }
        }
        .padding(12)
        .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
    }

    private func limitRows(_ limits: AccountRateLimits) -> some View {
        VStack(spacing: 11) {
            if let primary = limits.primary { LimitRow(window: primary) }
            if let secondary = limits.secondary { LimitRow(window: secondary) }
            if limits.primary == nil && limits.secondary == nil {
                unavailableRow("Limit pəncərəsi qaytarılmadı")
            }
        }
    }

    private func unavailableRow(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Yenilə") { model.refreshUsage(for: profile) }
                .disabled(!model.canMutateAccounts || !model.hasCredentials(profile))
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .medium))
        }
    }
}

private struct LimitRow: View {
    let window: RateLimitWindow

    private var tint: Color {
        if window.remainingPercent <= 15 { return Color(hex: "EF4444") }
        if window.remainingPercent <= 35 { return Color(hex: "F59E0B") }
        return Color(hex: "22C55E")
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack {
                Text(window.durationLabel)
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("\(Int(window.remainingPercent.rounded()))% qalıb")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(tint)
                        .frame(width: geometry.size.width * window.remainingPercent / 100)
                }
            }
            .frame(height: 6)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let reset = ResetTimeDisplay(timestamp: window.resetsAt)
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            Text("İstifadə: \(Int((100 - window.remainingPercent).rounded()))%")
                            Spacer(minLength: 8)
                            Text(reset.remainingText(asOf: context.date))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("İstifadə: \(Int((100 - window.remainingPercent).rounded()))%")
                            Text(reset.remainingText(asOf: context.date))
                        }
                    }
                    Text("Sıfırlanma: \(reset.absoluteText())")
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .help("Serverin bildirdiyi tarix. Saat qurşağı: \(TimeZone.autoupdatingCurrent.identifier)")
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
    }
}
