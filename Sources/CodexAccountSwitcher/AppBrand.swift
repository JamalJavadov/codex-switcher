import AppKit
import SwiftUI

@MainActor
enum AppBrand {
    static let credit = "GöyAlma tərəfindən hazırlanıb"
    static let website = URL(string: "https://itsgoyalma.com/az")!

    static var icon: some View {
        let appIcon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            .flatMap(NSImage.init(contentsOf:))
        let image = appIcon.map(Image.init(nsImage:)) ?? Image(systemName: "arrow.left.arrow.right")
        return image.resizable().scaledToFit().accessibilityHidden(true)
    }

    static func showAboutPanel() {
        let credits = NSMutableAttributedString(string: "\(credit)\n")
        credits.append(NSAttributedString(string: "itsgoyalma.com", attributes: [.link: website]))
        credits.append(NSAttributedString(string: "\n\nCodex hesablarını idarə etmək üçün müstəqil açıq mənbə layihəsi."))
        let range = NSRange(location: 0, length: credits.length)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        credits.addAttributes([
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style
        ], range: range)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
