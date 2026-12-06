import AppKit
// Renders the Burrow app icon (1024px PNG) to the path given as the first argument.
let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let rect = NSRect(x: 100, y: 100, width: 824, height: 824)
let path = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
NSGradient(colors: [NSColor(red: 0.47, green: 0.33, blue: 0.24, alpha: 1),
                    NSColor(red: 0.27, green: 0.18, blue: 0.13, alpha: 1)])!.draw(in: path, angle: -90)
// burrow entrance
NSColor(white: 0, alpha: 0.35).setFill()
NSBezierPath(ovalIn: NSRect(x: 262, y: 230, width: 500, height: 210)).fill()
let cfg = NSImage.SymbolConfiguration(pointSize: 420, weight: .semibold)
    .applying(.init(paletteColors: [.white]))
if let sym = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
    let s = sym.size
    sym.draw(in: NSRect(x: (size - s.width) / 2, y: 400, width: s.width, height: s.height))
}
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
