import SwiftUI

struct EditProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let profile: AccountProfile
    let focusesDescription: Bool
    @FocusState private var isDescriptionFocused: Bool
    @State private var name: String
    @State private var label: String
    @State private var profileDescription: String
    @State private var selectedColorHex: String

    init(profile: AccountProfile, focusesDescription: Bool = false) {
        self.profile = profile
        self.focusesDescription = focusesDescription
        _name = State(initialValue: profile.name)
        _label = State(initialValue: profile.accountLabel)
        _profileDescription = State(initialValue: profile.profileDescription ?? "")
        _selectedColorHex = State(initialValue: profile.colorHex)
    }

    private var cleanName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color(hex: selectedColorHex).opacity(0.18))
                    Text(cleanName.prefix(1).uppercased())
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: selectedColorHex))
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 4) {
                    Text(focusesDescription ? "Hesab açıqlaması" : "Profili redaktə et")
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                    Text("Giriş məlumatları dəyişdirilməyəcək.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Bağla", systemImage: "xmark.circle.fill") {
                    dismiss()
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
                .help("Redaktəni bağla")
            }

            VStack(alignment: .leading, spacing: 14) {
                labeledField("Profil adı", placeholder: "Məsələn: Şəxsi hesab", text: $name)

                if cleanName.isEmpty {
                    Label("Profil adı boş ola bilməz.", systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.orange)
                }

                labeledField(
                    "E-poçt",
                    placeholder: "Məsələn: ad@example.com",
                    text: $label
                )

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("Açıqlama (istəyə bağlı)")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        CopyTextButton(text: profileDescription, title: "Açıqlamanı kopyala")
                    }
                    TextEditor(text: $profileDescription)
                        .focused($isDescriptionFocused)
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .padding(7)
                        .frame(height: 110)
                        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(Color.white.opacity(0.10), lineWidth: 1)
                        )
                        .accessibilityLabel("Hesab açıqlaması")
                }

                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("Profil rəngi")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        ColorPicker("Xüsusi", selection: Binding(
                            get: { Color(hex: selectedColorHex) },
                            set: { newColor in
                                if let hex = newColor.toHex() {
                                    selectedColorHex = hex
                                }
                            }
                        ), supportsOpacity: false)
                        .font(.system(size: 11))
                        .labelsHidden()
                        .help("Sistem palitrasından xüsusi rəng seçin")
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                        ForEach(ProfileColor.allCases) { color in
                            Button {
                                selectedColorHex = color.rawValue
                            } label: {
                                Circle()
                                    .fill(Color(hex: color.rawValue))
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if selectedColorHex.caseInsensitiveCompare(color.rawValue) == .orderedSame {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .frame(width: 34, height: 34)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(color.displayName)
                            .accessibilityLabel("\(color.displayName) rəng")
                            .accessibilityAddTraits(selectedColorHex.caseInsensitiveCompare(color.rawValue) == .orderedSame ? .isSelected : [])
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button("Ləğv et") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Dəyişiklikləri saxla", systemImage: "checkmark") {
                    if model.updateProfile(
                        profile,
                        name: name,
                        label: label,
                        description: profileDescription,
                        colorHex: selectedColorHex
                    ) {
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: selectedColorHex))
                .keyboardShortcut(.defaultAction)
                .disabled(cleanName.isEmpty || model.isBusy || model.isStartingAllLimits)
            }
        }
        .padding(26)
        .frame(width: 470)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
        .task { isDescriptionFocused = focusesDescription }
    }

    private func labeledField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                CopyTextButton(text: text.wrappedValue, title: "\(title) kopyala")
            }
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }
}
