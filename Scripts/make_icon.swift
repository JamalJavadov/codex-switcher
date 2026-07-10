import AppKit
import Foundation

let output = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()

let canvas = NSRect(origin: .zero, size: size)
let background = NSGradient(colors: [
    NSColor(calibratedRed: 0.10, green: 0.20, blue: 0.48, alpha: 1),
    NSColor(calibratedRed: 0.35, green: 0.16, blue: 0.62, alpha: 1)
])!
let path = NSBezierPath(roundedRect: canvas.insetBy(dx: 48, dy: 48), xRadius: 220, yRadius: 220)
background.draw(in: path, angle: -45)

NSColor.white.withAlphaComponent(0.10).setFill()
NSBezierPath(ovalIn: NSRect(x: 470, y: 500, width: 520, height: 520)).fill()

let symbolConfig = NSImage.SymbolConfiguration(pointSize: 420, weight: .bold)
if let symbol = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)?.withSymbolConfiguration(symbolConfig) {
    let symbolSize = symbol.size
    let symbolRect = NSRect(
        x: (size.width - symbolSize.width) / 2,
        y: (size.height - symbolSize.height) / 2,
        width: symbolSize.width,
        height: symbolSize.height
    )
    symbol.draw(in: symbolRect, from: .zero, operation: .sourceOver, fraction: 1)
}

image.unlockFocus()
guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("İkon yaradıla bilmədi")
}
try png.write(to: URL(fileURLWithPath: output))
