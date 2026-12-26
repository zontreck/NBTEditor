// Makes the icon and the feature graphic for Google Play:
//   swift tool/store_screenshots/play-graphics.swift
// Google wants the graphic without the icon, prices, devices and store badges,
// and with what matters in the middle.
import AppKit

func picture(_ width: Int, _ height: Int, alpha: Bool, _ path: String, draw: () -> Void) {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  NSGraphicsContext.current!.imageInterpolation = .high
  draw()
  // JPEG has no alpha channel, which the graphic must not have.
  let data = alpha
    ? bitmap.representation(using: .png, properties: [:])!
    : bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.95])!
  try! data.write(to: URL(fileURLWithPath: path))
}

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
  NSColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
          blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func write(_ text: String, _ font: NSFont, _ color: NSColor, center: NSPoint) {
  let text = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
  let size = text.size()
  text.draw(at: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
}

try! FileManager.default.createDirectory(atPath: "store/android", withIntermediateDirectories: true)

picture(512, 512, alpha: true, "store/android/icon.png") {
  NSImage(contentsOfFile: "Icons/app/icon.png")!
    .draw(in: NSRect(x: 0, y: 0, width: 512, height: 512))
}

picture(1024, 500, alpha: false, "store/android/feature-graphic.jpg") {
  NSGradient(starting: color(0x0B4F4A), ending: color(0x0E111F))!
    .draw(in: NSRect(x: 0, y: 0, width: 1024, height: 500), angle: -60)

  // The badges of the tags, as in the app, fading towards the edges.
  let tags: [(String, Int)] = [
    ("B", 0xB3152F), ("S", 0x9A00A8), ("I", 0x3730B5), ("L", 0x007070), ("F", 0x8A6D00),
    ("{ }", 0x48617F), ("[I]", 0x3730B5), ("“”", 0x5E616E), ("[B]", 0xB3152F), ("D", 0xB55400),
  ]
  for side in 0..<2 {
    for index in 0..<10 {
      let column = index % 2, row = index / 2
      let x = CGFloat(30 + column * 92), y = CGFloat(28 + row * 94 + column * 24)
      let box = NSRect(x: side == 0 ? x : 1024 - x - 72, y: y, width: 72, height: 54)
      let tag = tags[(index + side * 5) % tags.count]
      color(tag.1, column == 0 ? 0.55 : 0.95).setFill()
      NSBezierPath(roundedRect: box, xRadius: 13, yRadius: 13).fill()
      write(tag.0, .systemFont(ofSize: 25, weight: .bold), .white.withAlphaComponent(column == 0 ? 0.6 : 1),
            center: NSPoint(x: box.midX, y: box.midY))
    }
  }
  write("NBT Editor", .systemFont(ofSize: 92, weight: .bold), .white, center: NSPoint(x: 512, y: 285))
  write("Open, edit and save NBT and SNBT", .systemFont(ofSize: 31, weight: .medium), color(0xA8F0E8),
        center: NSPoint(x: 512, y: 200))
}
