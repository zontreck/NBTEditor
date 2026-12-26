// Makes the images for the header of the App Store page and for its search
// results, and the showcases: the screenshots with a headline. Take those with
// store-screenshots.sh first.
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
func picture(_ width: Int, _ height: Int, safe: NSRect, _ name: String, badges: Bool = true,
             draw: (NSRect) -> Void) {
  // No alpha channel: Apple turns those down.
  let context = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
  let all = NSRect(x: 0, y: 0, width: width, height: height)
  let area = NSRect(x: safe.minX, y: CGFloat(height) - safe.maxY, width: safe.width, height: safe.height)
  sky(all)
  if badges { background(all, around: area) }
  draw(area)
  if showSafe && badges {
    NSColor.red.setStroke()
    let line = NSBezierPath(rect: area)
    line.lineWidth = 6
    line.stroke()
  }
  // The showcases are many, so they are JPEGs. The others have to be PNGs.
  let type = badges ? UTType.png : UTType.jpeg
  let url = URL(fileURLWithPath: "store/\(name).\(badges ? "png" : "jpg")")
  let file = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(file, context.makeImage()!,
                             [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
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

func sky(_ all: NSRect) {
  NSGradient(starting: color(0x0F6B62), ending: color(0x0E111F))!.draw(in: all, angle: -55)
}

/// Badges that get fainter towards the edges, and stay out of the middle.
func background(_ all: NSRect, around area: NSRect) {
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

picture(3840, 1646, safe: NSRect(x: 1097, y: 493, width: 1646, height: 661), "ios/header") { area in
  tree(area.insetBy(dx: 190, dy: 12))
}

picture(3840, 2560, safe: NSRect(x: 836, y: 765, width: 2168, height: 1030), "ios/search-results") { area in
  write("See and edit every value", .systemFont(ofSize: 158, weight: .bold), .white,
        x: area.midX, middle: area.maxY - 100, centered: true)
  tree(NSRect(x: area.minX + 194, y: area.minY + 14, width: area.width - 388, height: 772))
}

picture(5244, 2950, safe: NSRect(x: 1921, y: 660, width: 1402, height: 962), "ios/universal") { area in
  tree(NSRect(x: area.minX + 8, y: area.midY - 330, width: area.width - 16, height: 660))
}

// Showcases

let headlines = [
  ("1-tree", "Open NBT and SNBT files"),
  ("2-value", "Edit any value"),
  ("3-search", "Search names and values"),
  ("4-text", "Or edit it all as text"),
  ("5-devices", "Continue on another device"),
  ("6-dark", "Dark mode included"),
]

/// As large as fits, on as few lines as possible.
func headline(_ text: String, in rect: NSRect, size: CGFloat) {
  let style = NSMutableParagraphStyle()
  style.alignment = .center
  style.lineHeightMultiple = 0.98
  var size = size
  while true {
    let text = NSAttributedString(string: text, attributes: [
      .font: NSFont.systemFont(ofSize: size, weight: .bold),
      .foregroundColor: NSColor.white, .paragraphStyle: style,
    ])
    let needs = text.boundingRect(
      with: NSSize(width: rect.width, height: .infinity), options: .usesLineFragmentOrigin)
    if needs.height > rect.height {
      size *= 0.95
      continue
    }
    text.draw(with: NSRect(x: rect.minX, y: rect.midY - needs.height / 2,
                           width: rect.width, height: needs.height),
              options: .usesLineFragmentOrigin)
    return
  }
}

/// `corner` is a part of the width of the screenshot. A Mac's gets the title
/// bar that the window has.
func showcase(_ from: String, _ to: String, corner: CGFloat, canvas: NSSize? = nil, isMac: Bool = false) {
  try! FileManager.default.createDirectory(atPath: "store/\(to)", withIntermediateDirectories: true)
  for (scene, title) in headlines {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: "store/\(from)/\(scene).png")),
          let shot = NSBitmapImageRep(data: data) else { fatalError("store/\(from)/\(scene).png is missing") }
    let shotSize = NSSize(width: shot.pixelsWide, height: shot.pixelsHigh)
    let size = canvas ?? shotSize
    let bar = isMac ? shotSize.width * 28 / 1200 : 0
    let isWide = size.width > size.height
    let band = size.height * (isWide ? 0.155 : 0.15)
    let below = size.height * (isWide ? 0.05 : 0.035)
    let scale = min((size.height - band - below) / (shotSize.height + bar),
                    size.width * 0.88 / shotSize.width)
    let screen = NSRect(
      x: (size.width - shotSize.width * scale) / 2, y: below,
      width: shotSize.width * scale, height: (shotSize.height + bar) * scale)
    let all = NSRect(origin: .zero, size: size)
    picture(Int(size.width), Int(size.height), safe: all, "\(to)/\(scene)", badges: false) { _ in
      headline(title, in: NSRect(x: size.width * 0.06, y: screen.maxY + band * 0.1,
                                 width: size.width * 0.88, height: size.height - screen.maxY - band * 0.2),
               size: min(size.width * 0.092, size.height * 0.072))
      let radius = screen.width * corner
      let edge = isMac ? 0 : screen.width * (isWide ? 0.008 : 0.014)
      NSGraphicsContext.saveGraphicsState()
      let shadow = NSShadow()
      shadow.shadowColor = color(0x000000, 0.5)
      shadow.shadowBlurRadius = size.height * 0.02
      shadow.shadowOffset = NSSize(width: 0, height: -size.height * 0.006)
      shadow.set()
      box(screen.insetBy(dx: -edge, dy: -edge), radius + edge, color(0x05070D))
      NSGraphicsContext.restoreGraphicsState()

      NSGraphicsContext.saveGraphicsState()
      NSBezierPath(roundedRect: screen, xRadius: radius, yRadius: radius).addClip()
      let isDark = scene.contains("dark")
      color(isDark ? 0x1D2423 : 0xE6EDEB).setFill()
      screen.fill()
      shot.draw(in: NSRect(x: screen.minX, y: screen.minY, width: screen.width,
                           height: shotSize.height * scale))
      if isMac {
        let unit = screen.width / 1200, middle = screen.maxY - 14 * unit
        for (index, light) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
          box(NSRect(x: screen.minX + (12 + CGFloat(index) * 20) * unit, y: middle - 6 * unit,
                     width: 12 * unit, height: 12 * unit), 6 * unit, color(light))
        }
        write("NBT Editor", .systemFont(ofSize: 13 * unit, weight: .bold),
              color(isDark ? 0xDDE4E1 : 0x3F4947), x: screen.midX, middle: middle, centered: true)
      }
      NSGraphicsContext.restoreGraphicsState()
    }
  }
}

showcase("ios/iphone-6.9", "ios/showcase/iphone-6.9", corner: 0.12)
showcase("ios/iphone-6.3", "ios/showcase/iphone-6.3", corner: 0.12)
showcase("ios/iphone-duo-inner", "ios/showcase/iphone-duo-inner", corner: 0.035)
showcase("ios/iphone-duo-outer", "ios/showcase/iphone-duo-outer", corner: 0.07)
showcase("ios/ipad-13", "ios/showcase/ipad-13", corner: 0.025)
showcase("ios/ipad-11", "ios/showcase/ipad-11", corner: 0.03)
showcase("mac/window", "mac/showcase", corner: 0.012, canvas: NSSize(width: 2880, height: 1800), isMac: true)
