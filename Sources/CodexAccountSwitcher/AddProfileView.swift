import SwiftUI

struct AddProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var label = ""
    @State private var selectedColor = ProfileColor.blue

    private var canSubmit: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.isBusy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Codex hesabı əlavə et")
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                    Text("Profil yalnız bu Mac-də saxlanılacaq.")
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
            }

            VStack(alignment: .leading, spacing: 14) {
                labeledField("Profil adı", placeholder: "Məsələn: Şəxsi hesab", text: $name)
                labeledField("E-poçt və ya qeyd", placeholder: "Məsələn: ad@example.com", text: $label)

                VStack(alignment: .leading, spacing: 9) {
                    Text("Profil rəngi")
                        .font(.system(size: 12, weight: .medium))
                    HStack(spacing: 11) {
                        ForEach(ProfileColor.allCases) { color in
                            Button {
                                selectedColor = color
                            } label: {
                                Circle()
                                    .fill(Color(hex: color.rawValue))
                                    .frame(width: 25, height: 25)
                                    .overlay {
                                        if selectedColor == color {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Divider()

            VStack(spacing: 11) {
                Button {
                    model.addNewAccount(name: name, label: label, colorHex: selectedColor.rawValue)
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
                .tint(Color(hex: selectedColor.rawValue))
                .disabled(!canSubmit)

                Button {
                    model.addCurrentAccount(name: name, label: label, colorHex: selectedColor.rawValue)
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "square.and.arrow.down")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hazırkı aktiv hesabı əlavə et")
                                .fontWeight(.medium)
                            Text("İndi Codex-də açıq olan hesab idxal ediləcək")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.bordered)
                .disabled(!canSubmit)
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
    }

    private func labeledField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }
}
