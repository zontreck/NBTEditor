// Shows the size of images and whether they are see-through, which the stores
// refuse for most: swift tool/dev/check-images.swift store/android/phone/*.png
import AppKit

for path in CommandLine.arguments.dropFirst() {
  guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
    let image = NSBitmapImageRep(data: data)
  else {
    print("\(path): not an image")
    continue
  }
  var clear = 0
  if image.hasAlpha {
    for y in 0..<image.pixelsHigh {
      for x in 0..<image.pixelsWide where (image.colorAt(x: x, y: y)?.alphaComponent ?? 1) < 1 {
        clear += 1
      }
    }
  }
  let alpha = !image.hasAlpha ? "no alpha" : "alpha, \(clear) pixels see-through"
  print("\(path): \(image.pixelsWide)x\(image.pixelsHigh), \(data.count / 1024) KB, \(alpha)")
}
