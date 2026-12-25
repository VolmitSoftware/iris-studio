import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var pairing: FlutterMethodChannel?
  private var folders: FolderAccess?
  private var editors: CodeEditors?
  private var panes: [Int64: NSWindow] = [:]
  private var paneObservers: [Int64: NSObjectProtocol] = [:]
  private var paneChannel: FlutterMethodChannel?
  private var waitingForEditor = true
  private var pendingCode: String?

  // Keep a single launch event while Flutter loads assets. URL launches
  // contain no code. Files still require confirmation inside Studio.
  func handleOpen(_ urls: [URL]) {
    guard urls.count == 1, let url = urls.first else { return }
    let code: String
    if url.absoluteString == "iris-studio://connect" {
      code = ""
    } else if url.isFileURL && url.pathExtension.lowercased() == "pair" {
      code = readPairFile(url) ?? "invalid"
    } else {
      return
    }
    if waitingForEditor {
      pendingCode = code
    } else {
      pairing?.invokeMethod("review", arguments: code)
    }
    makeKeyAndOrderFront(nil)
  }

  private func readPairFile(_ url: URL) -> String? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
          values.isRegularFile == true, values.isSymbolicLink != true,
          let size = values.fileSize, (1...4098).contains(size),
          let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: 4099), data.count == size,
          let text = String(data: data, encoding: .utf8),
          text.hasPrefix("IRS1.") else { return nil }
    return text
  }

  override func awakeFromNib() {
    // Preserve the implicit view for plugins. Additional Flutter controllers
    // share this engine, including the editor's single in-memory draft.
    let engine = FlutterEngine(name: "Iris Studio", project: nil, allowHeadlessExecution: true)
    let flutterViewController = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    let multiView = NSSelectorFromString("enableMultiView")
    let canDetach = engine.responds(to: multiView)
    if canDetach {
      engine.viewController = nil
      engine.perform(multiView)
      engine.viewController = flutterViewController
    }
    let available = (self.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width:1440, height:880)
    self.minSize = NSSize(width:820, height:520)
    self.title = "Iris Studio"
    self.styleMask.insert(.fullSizeContentView)
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.titlebarSeparatorStyle = .none
    self.backgroundColor = NSColor(red:27/255, green:28/255, blue:31/255, alpha:1)
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width:min(1440,available.width), height:min(880,available.height - 40)))
    self.center()
    // A check draws like the real window, but nobody sees it and it takes no clicks.
    if ProcessInfo.processInfo.environment["IRIS_STUDIO_CHECK"] != nil {
      NSApp.setActivationPolicy(.accessory)
      // macOS stops the frames of a covered window.
      self.level = .screenSaver
      self.collectionBehavior = [.canJoinAllSpaces, .stationary]
      self.alphaValue = 0
      self.ignoresMouseEvents = true
    }

    RegisterGeneratedPlugins(registry: flutterViewController)
    let registrar = flutterViewController.registrar(forPlugin: "StudioPairing")
    let tools = FlutterMethodChannel(name: "iris.studio/panes", binaryMessenger: registrar.messenger)
    paneChannel = tools
    tools.setMethodCallHandler { [weak self, weak engine, weak tools] call, result in
      guard let self, let engine, canDetach else { result(nil); return }
      if call.method == "close", let id = call.arguments as? Int64 {
        self.panes[id]?.close()
        result(nil)
        return
      }
      if call.method == "show", let id = call.arguments as? Int64 {
        self.panes[id]?.makeKeyAndOrderFront(nil)
        result(nil)
        return
      }
      guard call.method == "open", let data = call.arguments as? [String: Any],
            let title = data["title"] as? String else { result(nil); return }
      let controller = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
      let id = controller.viewIdentifier
      let frame = NSRect(x: 0, y: 0, width: data["width"] as? CGFloat ?? 438,
                         height: data["height"] as? CGFloat ?? 680)
      let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable,
        .miniaturizable, .resizable], backing: .buffered, defer: false)
      // Each preview needs its own visible surface, even when macOS is set
      // to combine document windows into tabs.
      window.tabbingMode = .disallowed
      window.isReleasedWhenClosed = false
      window.title = title + " — Iris Studio"
      window.contentMinSize = NSSize(width: 340, height: 310)
      window.contentViewController = controller
      window.setContentSize(frame.size)
      window.center()
      if ProcessInfo.processInfo.environment["IRIS_STUDIO_CHECK"] == nil {
        window.setFrameAutosaveName("IrisPane." + title)
      }
      self.panes[id] = window
      self.paneObservers[id] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
          object: window, queue: .main) { [weak self, weak tools] _ in
        if let observer = self?.paneObservers.removeValue(forKey: id) {
          NotificationCenter.default.removeObserver(observer)
        }
        self?.panes[id] = nil
        tools?.invokeMethod("closed", arguments: id)
      }
      result(id)
    }
    folders = FolderAccess(registrar.messenger)
    editors = CodeEditors(registrar.messenger)
    pairing = FlutterMethodChannel(name: "iris.studio/pairing", binaryMessenger: registrar.messenger)
    pairing?.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "ready" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.waitingForEditor = false
      result(self.pendingCode)
      self.pendingCode = nil
    }

    super.awakeFromNib()
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
      object: self, queue: .main) { [weak self] _ in
        guard let self else { return }
        for pane in Array(self.panes.values) { pane.close() }
      }
    // Shell launches can bypass Launch Services (for example a local build).
    let args = CommandLine.arguments.dropFirst()
    if args.count == 1 && args.first == "--connect" {
      handleOpen([URL(string: "iris-studio://connect")!])
    } else if args.count == 2 && args.first == "--pair-file", let path = args.last {
      handleOpen([URL(fileURLWithPath: path)])
    }
  }
}
