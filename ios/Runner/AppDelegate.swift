import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let exporter = DocumentExporter()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    exporter.clearStagingFile()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let storage = FlutterMethodChannel(name: "studio.everafter/storage",
                                      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    storage.setMethodCallHandler { call, result in
      guard call.method == "directory" else { result(FlutterMethodNotImplemented); return }
      do {
        let url = try FileManager.default.url(for: .applicationSupportDirectory,
                                              in: .userDomainMask, appropriateFor: nil, create: true)
        result(url.path)
      } catch {
        result(FlutterError(code: "storage", message: error.localizedDescription, details: nil))
      }
    }
    let csv = FlutterMethodChannel(name: "studio.everafter/guest_csv",
                                   binaryMessenger: engineBridge.applicationRegistrar.messenger())
    csv.setMethodCallHandler { [exporter] call, result in
      guard call.method == "save" else { result(FlutterMethodNotImplemented); return }
      exporter.save(call.arguments, name: "everafter-guests.csv", result)
    }
    let plan = FlutterMethodChannel(name: "studio.everafter/plan_file",
                                    binaryMessenger: engineBridge.applicationRegistrar.messenger())
    plan.setMethodCallHandler { [exporter] call, result in
      guard call.method == "save" else { result(FlutterMethodNotImplemented); return }
      guard let args = call.arguments as? [String: Any],
            let name = args["name"] as? String,
            name.range(of: #"^everafter-plan-\d{4}-\d{2}-\d{2}\.json$"#,
                       options: .regularExpression) != nil else {
        result(FlutterError(code: "invalid_name", message: "Invalid plan file name.", details: nil))
        return
      }
      exporter.save(args["bytes"], name: name, result)
    }
  }
}

/// Give Files a temporary protected copy. The picker copies it to the user's
/// chosen destination, and we discard the staging file on save or cancel.
private final class DocumentExporter: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private let staging = FileManager.default.temporaryDirectory
    .appendingPathComponent("Everafter-Guest-Export", isDirectory: true)
  private var completion: FlutterResult?

  func clearStagingFile() {
    try? FileManager.default.removeItem(at: staging)
  }

  func save(_ arguments: Any?, name: String, _ result: @escaping FlutterResult) {
    guard completion == nil, let bytes = arguments as? FlutterStandardTypedData else {
      result(FlutterError(code: "export_unavailable", message: "A file export could not be started.", details: nil))
      return
    }
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }),
          var presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
      result(FlutterError(code: "no_picker", message: "The document picker could not open.", details: nil))
      return
    }
    while let next = presenter.presentedViewController { presenter = next }
    do {
      try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
      let file = staging.appendingPathComponent(name)
      try bytes.data.write(to: file, options: [.atomic, .completeFileProtection])
      completion = result
      let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
      picker.delegate = self
      picker.modalPresentationStyle = .formSheet
      presenter.present(picker, animated: true)
      picker.presentationController?.delegate = self
    } catch {
      clearStagingFile()
      result(FlutterError(code: "save_failed", message: "The file could not be prepared for export.", details: nil))
    }
  }

  private func finish(_ saved: Bool) {
    guard let result = completion else { return }
    completion = nil
    clearStagingFile()
    result(saved)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(false) }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish(false) }
}

