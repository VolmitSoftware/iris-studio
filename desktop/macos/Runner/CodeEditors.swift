import Cocoa
import FlutterMacOS

/// Finds text editors by their bundle identifiers and opens files and folders in them.
final class CodeEditors {
  private let channel: FlutterMethodChannel

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "iris.studio/editors", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let words = call.arguments as? [String] ?? []
      switch call.method {
      case "find":
        result(words.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
      case "open" where words.count == 2:
        guard let program = NSWorkspace.shared.urlForApplication(withBundleIdentifier: words[0]) else {
          result(FlutterError(code: "editor", message: "The editor is no longer on this Mac", details: nil))
          return
        }
        NSWorkspace.shared.open([URL(fileURLWithPath: words[1])], withApplicationAt: program,
                                configuration: NSWorkspace.OpenConfiguration()) { _, error in
          DispatchQueue.main.async {
            result(error.map { FlutterError(code: "editor", message: $0.localizedDescription, details: nil) })
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
