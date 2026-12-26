import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.setContentSize(NSSize(width: 1200, height: 760))
    self.contentMinSize = NSSize(width: 360, height: 480)
    self.center()
    // The night sky of the splash, until Flutter draws it.
    let sky = NSColor(red: 14 / 255, green: 17 / 255, blue: 31 / 255, alpha: 1)
    self.backgroundColor = sky
    flutterViewController.backgroundColor = sky

    RegisterGeneratedPlugins(registry: flutterViewController)
    ICloudDocuments.register(with: flutterViewController.engine.binaryMessenger)

    self.delegate = self
    super.awakeFromNib()
  }

  /// Closing the only window quits, and quitting is what the app is asked
  /// about first, so that it can offer to save.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }
}
