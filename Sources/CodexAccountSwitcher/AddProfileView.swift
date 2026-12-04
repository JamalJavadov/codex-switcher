import SwiftUI

struct AddProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var label: String
    @State private var profileDescription = ""
    @State private var selectedColorHex = ProfileColor.blue.rawValue

    let isDetectedCurrentAccount: Bool

    init(initialLabel: String = "", isDetectedCurrentAccount: Bool = false) {
        _label = State(initialValue: initialLabel)
        self.isDetectedCurrentAccount = isDetectedCurrentAccount
    }

    private var canSubmit: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.isBusy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Codex hesabı əlavə et")
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                    Text(isDetectedCurrentAccount ? "Cari Codex hesabı hələ siyahıda yoxdur." : "Profil yalnız bu Mac-də saxlanılacaq.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Əlavə etmə pəncərəsini bağla")
            }

            VStack(alignment: .leading, spacing: 14) {
                if isDetectedCurrentAccount {
                    Label("Hesab aşkarlandı. Profil məlumatlarını tamamlayıb onu siyahıya əlavə edin.", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: "6EE7A2"))
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: "22C55E").opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                }

                labeledField("Profil adı", placeholder: "Məsələn: Şəxsi hesab", text: $name)
                labeledField("E-poçt", placeholder: "Məsələn: ad@example.com", text: $label)

                VStack(alignment: .leading, spacing: 7) {
                    Text("Açıqlama (istəyə bağlı)")
                        .font(.system(size: 12, weight: .medium))
                    TextEditor(text: $profileDescription)
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .padding(7)
                        .frame(height: 62)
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
                                    .frame(width: 26, height: 26)
                                    .overlay {
                                        if selectedColorHex.caseInsensitiveCompare(color.rawValue) == .orderedSame {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .frame(width: 32, height: 32)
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

            VStack(spacing: 11) {
                if !isDetectedCurrentAccount {
                Button {
                    model.addNewAccount(
                        name: name,
                        label: label,
                        description: profileDescription,
                        colorHex: selectedColorHex
                    )
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "safari")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Yeni hesabla giriş et")
                                .fontWeight(.semibold)
                            Text("Rəsmi OpenAI giriş səhifəsi brauzerdə açılacaq")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: selectedColorHex))
                .disabled(!canSubmit)
                }

                if isDetectedCurrentAccount {
                    importCurrentAccountButton
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: selectedColorHex))
                } else {
                    importCurrentAccountButton
                        .buttonStyle(.bordered)
                }
            }

            HStack(spacing: 7) {
                Image(systemName: "lock.shield")
                Text("Proqram OpenAI parolunuzu görmür və saxlamır.")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
        .padding(26)
        .frame(width: 470)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
        .onDisappear {
            model.finishAddFlow()
        }
    }

    private func labeledField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private var importCurrentAccountButton: some View {
        Button {
            model.addCurrentAccount(
                name: name,
                label: label,
                description: profileDescription,
                colorHex: selectedColorHex
            )
            dismiss()
        } label: {
            HStack {
                Image(systemName: "square.and.arrow.down")
                VStack(alignment: .leading, spacing: 2) {
                    Text(isDetectedCurrentAccount ? "Aşkar edilmiş hesabı əlavə et" : "Hazırkı aktiv hesabı əlavə et")
                        .fontWeight(.medium)
                    Text(isDetectedCurrentAccount ? "Cari giriş təhlükəsiz şəkildə Keychain-də saxlanacaq" : "İndi Codex-də açıq olan hesab idxal ediləcək")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46)
        }
        .disabled(!canSubmit)
    }
}
