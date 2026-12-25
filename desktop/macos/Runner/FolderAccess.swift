import Cocoa
import FlutterMacOS

/// Keeps the folders that the user chose readable after a restart. The sandbox forgets them, but
/// a bookmark brings one back, also when it was moved or renamed.
final class FolderAccess {
  private let channel: FlutterMethodChannel
  private var open: [String: [URL]] = [:]

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "iris.studio/folders", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, let text = call.arguments as? String else { result(FlutterMethodNotImplemented); return }
      switch call.method {
      case "keep":
        result(self.bookmark(URL(fileURLWithPath: text, isDirectory: true)))
      case "enter":
        result(self.enter(text))
      case "leave":
        self.open[text]?.popLast()?.stopAccessingSecurityScopedResource()
        if self.open[text]?.isEmpty == true { self.open[text] = nil }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func bookmark(_ url: URL) -> String? {
    try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
      .base64EncodedString()
  }

  private func enter(_ text: String) -> [String]? {
    var stale = false
    guard let data = Data(base64Encoded: text),
          let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                             relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
    if url.startAccessingSecurityScopedResource() { open[url.path, default: []].append(url) }
    return [url.path, stale ? bookmark(url) ?? text : text]
  }
}
