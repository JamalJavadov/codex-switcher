import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else {
    fatalError("Usage: swift Scripts/make_icon.swift mascot.png AppIcon.png")
}
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
guard let mascot = NSImage(contentsOf: source) else {
    fatalError("Could not load the GöyAlma mascot")
}
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()

let canvas = NSRect(origin: .zero, size: size)
let background = NSGradient(colors: [
    NSColor(srgbRed: 0.10, green: 0.20, blue: 0.40, alpha: 1),
    NSColor(srgbRed: 0.024, green: 0.075, blue: 0.161, alpha: 1)
])!
let path = NSBezierPath(roundedRect: canvas.insetBy(dx: 48, dy: 48), xRadius: 220, yRadius: 220)
background.draw(in: path, angle: -45)

mascot.draw(in: canvas.insetBy(dx: 94, dy: 94), from: .zero, operation: .sourceOver, fraction: 1)

image.unlockFocus()
guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("İkon yaradıla bilmədi")
}
try png.write(to: output)
