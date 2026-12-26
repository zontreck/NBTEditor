// Makes the images for the header of the App Store page and for its search
// results:
//   swift tool/store_screenshots/apple-graphics.swift [--safe]
// What matters stays inside of the area that Apple shows on every device;
// --safe draws a red line around it, to check. Sizes and areas:
// https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications/
import AppKit
import UniformTypeIdentifiers

let showSafe = CommandLine.arguments.contains("--safe")

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
  NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
          blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// `safe` counts from the top left, as Apple gives it.
func picture(_ width: Int, _ height: Int, safe: NSRect, _ name: String, draw: (NSRect) -> Void) {
  // No alpha channel: Apple turns those down.
  let context = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
  let all = NSRect(x: 0, y: 0, width: width, height: height)
  let area = NSRect(x: safe.minX, y: CGFloat(height) - safe.maxY, width: safe.width, height: safe.height)
  background(all, around: area)
  draw(area)
  if showSafe {
    NSColor.red.setStroke()
    let line = NSBezierPath(rect: area)
    line.lineWidth = 6
    line.stroke()
  }
  let url = URL(fileURLWithPath: "store/ios/\(name).png")
  let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(file, context.makeImage()!, nil)
  guard CGImageDestinationFinalize(file) else { fatalError("\(name) can't be written") }
}

func box(_ rect: NSRect, _ radius: CGFloat, _ fill: NSColor) {
  fill.setFill()
  NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}

/// Returns how wide it is.
@discardableResult
func write(_ text: String, _ font: NSFont, _ color: NSColor, x: CGFloat, middle: CGFloat,
           centered: Bool = false) -> CGFloat {
  let text = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
  let size = text.size()
  text.draw(at: NSPoint(x: centered ? x - size.width / 2 : x, y: middle - size.height / 2))
  return size.width
}

/// The badges that the app has for the types of tags.
let badges: [(String, Int)] = [
  ("{ }", 0x48617F), ("I", 0x3730B5), ("“”", 0x5E616E), ("F", 0x8A6D00), ("B", 0xB3152F),
  ("[I]", 0x3730B5), ("L", 0x007070), ("S", 0x9A00A8), ("D", 0xB55400), ("[B]", 0xB3152F),
]

func badge(_ badge: (String, Int), _ rect: NSRect, _ alpha: CGFloat = 1) {
  box(rect, rect.height * 0.24, color(badge.1, alpha))
  write(badge.0, .systemFont(ofSize: rect.height * 0.5, weight: .bold), color(0xFFFFFF, alpha),
        x: rect.midX, middle: rect.midY, centered: true)
}

/// Badges that get fainter towards the edges, and stay out of the middle.
func background(_ all: NSRect, around area: NSRect) {
  NSGradient(starting: color(0x0F6B62), ending: color(0x0E111F))!.draw(in: all, angle: -55)
  let unit = all.height / 11
  let free = area.insetBy(dx: -unit * 0.9, dy: -unit * 0.7)
  var index = 0
  for column in 0...Int(all.width / (unit * 2.1)) {
    for row in 0...Int(all.height / (unit * 1.7)) {
      index += 1
      let rect = NSRect(
        x: CGFloat(column) * unit * 2.1 + unit * 0.4,
        y: CGFloat(row) * unit * 1.7 + (column % 2 == 0 ? 0.1 : 0.95) * unit - unit * 0.5,
        width: unit * 1.25, height: unit * 0.94)
      if rect.intersects(free) { continue }
      let away = abs(rect.midX - all.midX) / (all.width / 2)
      badge(badges[(index * 3 + column) % badges.count], rect, 0.40 - 0.26 * away)
    }
  }
}

/// A piece of the app's tree: badge, name and value.
struct Line {
  let badge: Int, name: String, value: String, depth: CGFloat
  var chosen = false
}
let lines = [
  Line(badge: 0, name: "player.dat", value: "16 tags", depth: 0),
  Line(badge: 2, name: "Name", value: "“Alex”", depth: 1),
  Line(badge: 3, name: "Health", value: "18.5", depth: 1, chosen: true),
  Line(badge: 1, name: "XpLevel", value: "27", depth: 1),
]

func tree(_ rect: NSRect) {
  NSGraphicsContext.saveGraphicsState()
  let shadow = NSShadow()
  shadow.shadowColor = color(0x000000, 0.45)
  shadow.shadowBlurRadius = rect.height * 0.08
  shadow.shadowOffset = NSSize(width: 0, height: -rect.height * 0.025)
  shadow.set()
  box(rect, rect.height * 0.08, color(0xF5FBF9))
  NSGraphicsContext.restoreGraphicsState()

  let edge = rect.height * 0.07
  let step = (rect.height - edge * 2) / CGFloat(lines.count)
  for (index, line) in lines.enumerated() {
    let row = NSRect(x: rect.minX + edge, y: rect.maxY - edge - step * CGFloat(index + 1),
                     width: rect.width - edge * 2, height: step)
    if line.chosen {
      let mark = row.insetBy(dx: 0, dy: step * 0.06)
      box(mark, step * 0.2, color(0xCCE8E3))
      color(0x006B63).setStroke()
      let outline = NSBezierPath(roundedRect: mark, xRadius: step * 0.2, yRadius: step * 0.2)
      outline.lineWidth = step * 0.025
      outline.stroke()
    }
    var x = row.minX + step * (0.3 + line.depth * 0.6)
    let sign = NSRect(x: x, y: row.midY - step * 0.28, width: step * 0.76, height: step * 0.56)
    badge(badges[line.badge], sign)
    x = sign.maxX + step * 0.3
    x += write(line.name, .systemFont(ofSize: step * 0.4, weight: .semibold), color(0x171D1B),
               x: x, middle: row.midY) + step * 0.34
    write(line.value, .systemFont(ofSize: step * 0.4), color(0x3F4947), x: x, middle: row.midY)
  }
}

try! FileManager.default.createDirectory(atPath: "store/ios", withIntermediateDirectories: true)

picture(3840, 1646, safe: NSRect(x: 1097, y: 493, width: 1646, height: 661), "header") { area in
  tree(area.insetBy(dx: 190, dy: 12))
}

picture(3840, 2560, safe: NSRect(x: 836, y: 765, width: 2168, height: 1030), "search-results") { area in
  write("See and edit every value", .systemFont(ofSize: 158, weight: .bold), .white,
        x: area.midX, middle: area.maxY - 100, centered: true)
  tree(NSRect(x: area.minX + 194, y: area.minY + 14, width: area.width - 388, height: 772))
}

picture(5244, 2950, safe: NSRect(x: 1921, y: 660, width: 1402, height: 962), "universal") { area in
  tree(NSRect(x: area.minX + 8, y: area.midY - 330, width: area.width - 16, height: 660))
}
