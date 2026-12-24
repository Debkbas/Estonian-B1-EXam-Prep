import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    MenuBar.shared = MenuBar(
      messenger: flutterViewController.engine.binaryMessenger, window: self)

    super.awakeFromNib()
  }

  /// With the streak in the menu bar, closing only hides the window.
  override func close() {
    if MenuBar.shared?.isShown == true {
      orderOut(nil)
    } else {
      super.close()
    }
  }
}

/// The streak in the menu bar. What it says comes from Dart (day_status.dart).
class MenuBar: NSObject, NSMenuDelegate {
  static var shared: MenuBar?

  private let channel: FlutterMethodChannel
  private weak var window: NSWindow?
  private var item: NSStatusItem?
  private var activity: NSObjectProtocol?

  var isShown: Bool { return item != nil }

  init(messenger: FlutterBinaryMessenger, window: NSWindow) {
    channel = FlutterMethodChannel(name: "rada/menubar", binaryMessenger: messenger)
    self.window = window
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "show":
        self?.show(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "hide":
        self?.hide()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(refresh), name: .NSCalendarDayChanged, object: nil)
  }

  private func show(_ args: [String: Any]) {
    let item = self.item ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    self.item = item
    if let button = item.button {
      button.image = NSImage(
        systemSymbolName: "flame", accessibilityDescription: "Rada")
      button.imagePosition = .imageLeading
      button.title = args["title"] as? String ?? ""
    }
    // The same menu object, so an open menu changes in place.
    let menu = item.menu ?? NSMenu()
    menu.delegate = self
    menu.autoenablesItems = false
    menu.removeAllItems()
    for line in args["lines"] as? [String] ?? [] {
      menu.addItem(withTitle: line, action: nil, keyEquivalent: "").isEnabled = false
    }
    menu.addItem(.separator())
    menu.addItem(
      withTitle: args["open"] as? String ?? "Open", action: #selector(openWindow),
      keyEquivalent: ""
    ).target = self
    menu.addItem(
      withTitle: args["quit"] as? String ?? "Quit", action: #selector(quit), keyEquivalent: ""
    ).target = self
    item.menu = menu
    keepAwake(args["keepAwake"] as? Bool ?? false)
  }

  private func hide() {
    keepAwake(false)
    guard let item = item else { return }
    NSStatusBar.system.removeStatusItem(item)
    self.item = nil
  }

  /// A hidden app is slowed down, which phones would notice. The Mac itself
  /// may still go to sleep.
  private func keepAwake(_ on: Bool) {
    if on, activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Speech for a paired phone")
    } else if !on, let running = activity {
      ProcessInfo.processInfo.endActivity(running)
      activity = nil
    }
  }

  func menuWillOpen(_ menu: NSMenu) {
    refresh()
  }

  @objc private func refresh() {
    DispatchQueue.main.async { self.channel.invokeMethod("refresh", arguments: nil) }
  }

  @objc func openWindow() {
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  @objc private func quit() {
    NSApp.terminate(nil)
  }
}
