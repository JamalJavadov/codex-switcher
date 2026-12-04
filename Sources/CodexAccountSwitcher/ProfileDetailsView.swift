import AppKit
import SwiftUI

@MainActor
enum ProfileClipboard {
    @discardableResult
    static func copy(_ text: String, to pasteboard: NSPasteboard = .general) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }
}

struct CopyTextButton: View {
    let text: String
    let title: String
    @State private var copied: Bool?
    @State private var copyRevision = 0

    private var feedback: String {
        switch copied {
        case true: "Kopyalandı"
        case false: "Kopyalanmadı — yenidən sınayın"
        case nil: title
        }
    }

    var body: some View {
        Button {
            copied = ProfileClipboard.copy(text)
            copyRevision += 1
        } label: {
            Image(systemName: copied == true ? "checkmark" : copied == false ? "exclamationmark.circle" : "doc.on.doc")
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(copied == true ? Color.green : Color.secondary)
        .help(feedback)
        .accessibilityLabel(title)
        .accessibilityValue(copied == nil ? "" : feedback)
        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .task(id: copyRevision) {
            guard copyRevision > 0 else { return }
            do {
                try await Task.sleep(for: .seconds(2))
                copied = nil
            } catch { }
        }
        .onChange(of: text) { _, _ in copied = nil }
    }
}

struct ProfileDescriptionView: View {
    @EnvironmentObject private var model: AppModel
    let profile: AccountProfile
    @State private var isVisible = false
    @State private var isEditing = false

    private var description: String { profile.profileDescription ?? "" }
    private var hasDescription: Bool { !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                if hasDescription {
                    Text("Açıqlama")
                        .font(.system(size: 12, weight: .medium))
                    Text(isVisible ? "Açıq" : "Gizli")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)

                    Button {
                        isVisible.toggle()
                    } label: {
                        Image(systemName: isVisible ? "eye.slash" : "eye")
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help(isVisible ? "Açıqlamanı gizlət" : "Açıqlamanı göstər")
                    .accessibilityLabel(isVisible ? "Açıqlamanı gizlət" : "Açıqlamanı göstər")
                    .accessibilityValue(isVisible ? "Açıq" : "Gizli")

                    CopyTextButton(text: description, title: "Açıqlamanı kopyala")

                    Button {
                        isEditing = true
                    } label: {
                        Image(systemName: "pencil")
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help("Açıqlamanı redaktə et")
                    .accessibilityLabel("Açıqlamanı redaktə et")
                    .disabled(model.isBusy || model.isStartingAllLimits)
                } else {
                    Button {
                        isEditing = true
                    } label: {
                        Label("Açıqlama əlavə et", systemImage: "plus")
                            .font(.system(size: 12, weight: .medium))
                            .frame(minHeight: 28)
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.isBusy || model.isStartingAllLimits)
                    Spacer()
                }
            }

            if hasDescription && isVisible {
                // Hidden content is removed from the view and accessibility tree, not merely masked.
                Text(description)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        .sheet(isPresented: $isEditing) {
            EditProfileView(profile: profile, focusesDescription: true)
                .environmentObject(model)
        }
        .onChange(of: profile.profileDescription) { _, _ in isVisible = false }
    }
}
