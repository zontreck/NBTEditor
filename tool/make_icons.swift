// Makes the pictures in Icons/app from Icons/PNG/nbteditor.png:
//   swift tool/make_icons.swift
//   dart run flutter_launcher_icons
import AppKit

let art = NSImage(contentsOfFile: "Icons/PNG/nbteditor.png")!

/// `scale`: how much of the picture the art takes. `card`: how much of it the
/// dark card behind the art takes, or 0 for none.
func make(_ name: String, size: Int, scale: CGFloat, card: CGFloat, radius: CGFloat = 0) {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  NSGraphicsContext.current!.imageInterpolation = .high
  func square(_ part: CGFloat) -> NSRect {
    let side = CGFloat(size) * part, edge = (CGFloat(size) - side) / 2
    return NSRect(x: edge, y: edge, width: side, height: side)
  }
  if card > 0 {
    let box = square(card)
    NSGradient(
      starting: NSColor(red: 0.16, green: 0.19, blue: 0.29, alpha: 1),
      ending: NSColor(red: 0.055, green: 0.067, blue: 0.122, alpha: 1))!
      .draw(in: NSBezierPath(roundedRect: box, xRadius: box.width * radius,
                             yRadius: box.width * radius), angle: -90)
  }
  art.draw(in: square(scale))
  try! bitmap.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: "Icons/app/\(name).png"))
}

make("logo", size: 336, scale: 0.78, card: 1, radius: 0.22)
make("icon", size: 1024, scale: 0.78, card: 1)
make("icon_macos", size: 1024, scale: 0.62, card: 0.805, radius: 0.225)
make("icon_foreground", size: 1024, scale: 0.5, card: 0)
