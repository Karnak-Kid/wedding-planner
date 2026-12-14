import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    var windowFrame = self.frame
    if let visible = screen?.visibleFrame {
      windowFrame.size.width = min(windowFrame.width, visible.width)
      windowFrame.size.height = min(windowFrame.height, visible.height)
    }
    self.contentViewController = flutterViewController
    contentMinSize = NSSize(width: 360, height: 480)
    self.setFrame(windowFrame, display: true)
    center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    let storage = FlutterMethodChannel(
      name: "studio.everafter/storage",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    storage.setMethodCallHandler { call, result in
      guard call.method == "directory" else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        let directory = try FileManager.default.url(
          for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        result(directory.path)
      } catch {
        result(FlutterError(code: "storage", message: error.localizedDescription, details: nil))
      }
    }

    super.awakeFromNib()
  }
}
