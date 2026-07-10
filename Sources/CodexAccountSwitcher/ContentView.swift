import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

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
            AddProfileView()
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
            "Codex yenidən başladılacaq",
            isPresented: Binding(
                get: { model.pendingActivation != nil },
                set: { if !$0 { model.pendingActivation = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Hesabı dəyiş və Codex-i aç") {
                model.confirmPendingActivation()
            }
            Button("Ləğv et", role: .cancel) {
                model.pendingActivation = nil
            }
        } message: {
            Text("Açıq Codex pəncərələri bağlanacaq. Davam etməzdən əvvəl yarımçıq işinizi saxlayın.")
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
        .task {
            model.refreshAllUsage()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                model.refreshAllUsage()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 13)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "5B8CFF"), Color(hex: "8257E5")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text("Codex Account Switcher")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                Text("Hesablarınız arasında təhlükəsiz keçid")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("\(model.profiles.count) / \(AppModel.maximumProfiles) hesab")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.06), in: Capsule())

            Button {
                model.refreshAllUsage()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.bordered)
            .help("Bütün limitləri yenilə")
            .disabled(model.isRefreshingUsage || model.profiles.isEmpty)

            Button {
                model.isAddSheetPresented = true
            } label: {
                Label("Hesab əlavə et", systemImage: "plus")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(hex: "4F7CFF"))
            .disabled(model.profiles.count >= AppModel.maximumProfiles || model.isBusy)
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
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 16)], spacing: 16) {
                    ForEach(model.profiles) { profile in
                        ProfileCard(profile: profile)
                            .environmentObject(model)
                    }
                }
                .padding(28)
            }
            .overlay(alignment: .bottom) {
                if model.loginInProgress { loginBanner }
            }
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
    let profile: AccountProfile

    private var isActive: Bool { model.activeProfileID == profile.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 13) {
                ZStack {
                    Circle().fill(Color(hex: profile.colorHex).opacity(0.18))
                    Text(profile.name.prefix(1).uppercased())
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: profile.colorHex))
                }
                .frame(width: 46, height: 46)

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
                    Text(profile.accountLabel.isEmpty ? "Codex hesabı" : profile.accountLabel)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    isDeleteConfirmationPresented = true
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Profili sil")
                .disabled(isActive || model.isBusy)
            }

            RateLimitsView(profile: profile)
                .environmentObject(model)

            HStack {
                Label(
                    model.hasCredentials(profile) ? "Keychain-də qorunur" : "Giriş tələb olunur",
                    systemImage: model.hasCredentials(profile) ? "lock.fill" : "exclamationmark.triangle.fill"
                )
                .font(.system(size: 11))
                .foregroundStyle(model.hasCredentials(profile) ? .secondary : Color.orange)

                Spacer()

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
                .disabled(model.isBusy)

                Button(isActive ? "Hazırda aktivdir" : "Bu hesaba keç") {
                    model.requestActivation(profile)
                }
                .buttonStyle(.borderedProminent)
                .tint(isActive ? Color.white.opacity(0.10) : Color(hex: profile.colorHex))
                .disabled(isActive || model.isBusy || !model.hasCredentials(profile))
            }

        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(Color.white.opacity(isActive ? 0.075 : 0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(isActive ? Color(hex: profile.colorHex).opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
                )
        )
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
}

private struct RateLimitsView: View {
    @EnvironmentObject private var model: AppModel
    let profile: AccountProfile

    var body: some View {
        Group {
            switch model.usageState(for: profile) {
            case .loaded(let limits):
                VStack(spacing: 11) {
                    if let primary = limits.primary {
                        LimitRow(window: primary)
                    }
                    if let secondary = limits.secondary {
                        LimitRow(window: secondary)
                    }
                    if limits.primary == nil && limits.secondary == nil {
                        unavailableRow("Limit pəncərəsi qaytarılmadı")
                    }
                }
            case .loading:
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small)
                    Text("Limitlər yenilənir…")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .font(.system(size: 11))
            case .unavailable:
                unavailableRow("Limitlər oxunmadı")
            case nil:
                unavailableRow("Limitləri göstərmək üçün yeniləyin")
            }
        }
        .padding(12)
        .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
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

    private var resetText: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "az_AZ")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: window.resetDate, relativeTo: Date())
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
            HStack {
                Text("İstifadə: \(Int(window.usedPercent.rounded()))%")
                Spacer()
                Text("Sıfırlanma: \(resetText)")
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.tertiary)
        }
    }
}
