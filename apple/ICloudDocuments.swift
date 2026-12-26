import Foundation

#if os(macOS)
  import FlutterMacOS
  import IOKit
#else
  import Flutter
  import UIKit
#endif

/// The app's folder in iCloud Drive, for lib/astara/device.dart. The iOS and
/// the macOS app share this file.
enum ICloudDocuments {
  // Files may have to be downloaded first, and nobody should wait for that.
  private static let queue = DispatchQueue(
    label: "nbtedit.icloud", qos: .userInitiated, attributes: .concurrent)

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "nbtedit/icloud", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        queue.async {
          let answer: Any?
          do {
            answer = try handle(call)
          } catch {
            answer = FlutterError(
              code: "icloud", message: error.localizedDescription, details: nil)
          }
          DispatchQueue.main.async { result(answer) }
        }
      }
    FlutterMethodChannel(name: "nbtedit/device", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        #if os(iOS)
          if call.method == "name" { return result(UIDevice.current.name) }
        #else
          if call.method == "id" { return result(hardwareId()) }
        #endif
        result(FlutterMethodNotImplemented)
      }
  }

  #if os(macOS)
    /// The Mac's own identifier. lib/astara/device.dart only asks for it outside
    /// of the Mac App Store.
    private static func hardwareId() -> String? {
      let device = IOServiceGetMatchingService(
        kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
      guard device != 0 else { return nil }
      defer { IOObjectRelease(device) }
      return IORegistryEntryCreateCFProperty(
        device, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0
      )?.takeRetainedValue() as? String
    }
  #endif

  private struct Problem: LocalizedError {
    let errorDescription: String?
  }

  private static func handle(_ call: FlutterMethodCall) throws -> Any? {
    if call.method == "available" { return folder() != nil }
    guard let folder = folder() else {
      throw Problem(errorDescription: "Sign in to iCloud and turn on iCloud Drive first.")
    }
    if call.method == "list" { return try list(folder) }

    let arguments = call.arguments as? [String: Any]
    // A name, never a path.
    guard let name = arguments?["name"] as? String, !name.isEmpty,
      !name.hasPrefix("."), !name.contains("/")
    else { throw Problem(errorDescription: "This name can’t be used.") }
    let file = folder.appendingPathComponent(name)
    switch call.method {
    case "read":
      return FlutterStandardTypedData(bytes: try read(file))
    case "write":
      guard let bytes = arguments?["bytes"] as? FlutterStandardTypedData else {
        throw Problem(errorDescription: "There is nothing to save.")
      }
      try write(bytes.data, to: file)
      return nil
    default:
      return FlutterMethodNotImplemented
    }
  }

  /// Nil when nobody is signed in to iCloud, or the app isn't allowed to.
  private static func folder() -> URL? {
    guard FileManager.default.ubiquityIdentityToken != nil,
      let container = FileManager.default.url(forUbiquityContainerIdentifier: nil)
    else { return nil }
    let folder = container.appendingPathComponent("Documents", isDirectory: true)
    try? FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true)
    return folder
  }

  private static func list(_ folder: URL) throws -> [[String: Any]] {
    let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
    return try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: Array(keys)
    ).compactMap { url in
      var name = url.lastPathComponent
      // Older systems show what isn't downloaded yet as ".level.dat.icloud".
      if name.hasPrefix("."), name.hasSuffix(".icloud") {
        name = String(name.dropFirst().dropLast(".icloud".count))
      } else if name.hasPrefix(".") {
        return nil
      }
      let values = try? url.resourceValues(forKeys: keys)
      guard values?.isRegularFile == true else { return nil }
      let modified = values?.contentModificationDate ?? .distantPast
      return [
        "name": name,
        "modified": Int64(max(0, modified.timeIntervalSince1970) * 1000),
      ]
    }
  }

  /// Downloads it first, if need be.
  private static func read(_ file: URL) throws -> Data {
    try? FileManager.default.startDownloadingUbiquitousItem(at: file)
    var problem: NSError?
    var data: Result<Data, Error>?
    NSFileCoordinator().coordinate(readingItemAt: file, error: &problem) { url in
      data = Result { try Data(contentsOf: url) }
    }
    if let problem { throw problem }
    return try data!.get()
  }

  private static func write(_ bytes: Data, to file: URL) throws {
    var problem: NSError?
    var done: Result<Void, Error>?
    NSFileCoordinator().coordinate(
      writingItemAt: file, options: .forReplacing, error: &problem
    ) { url in
      done = Result { try bytes.write(to: url, options: .atomic) }
    }
    if let problem { throw problem }
    try done!.get()
  }
}
