import Cocoa
import FlutterMacOS
import WebKit
import webview_flutter_wkwebview

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "Guard Browser"
    self.minSize = NSSize(width: 420, height: 560)
    self.setContentSize(NSSize(width: 1200, height: 820))
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    ContentBlockerPlugin.pluginRegistry = flutterViewController
    ContentBlockerPlugin.register(
      with: flutterViewController.registrar(forPlugin: "ContentBlockerPlugin"))

    super.awakeFromNib()
  }
}

/// Blocks third-party requests to tracker domains using a WebKit content rule
/// list, the same mechanism Safari content blockers use. Same behaviour as the
/// iPhone version in ios/Runner/AppDelegate.swift.
class ContentBlockerPlugin: NSObject, FlutterPlugin {
  /// The macOS web view lookup needs the app's plugin registry (on iPhone it
  /// takes the registrar), so the window hands it over before registering.
  static weak var pluginRegistry: FlutterPluginRegistry?

  private let registrar: FlutterPluginRegistrar
  private var ruleList: WKContentRuleList?
  private var webViews: [Int64: WKWebView] = [:]
  private var enabled: [Int64: Bool] = [:]

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    super.init()
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "guard_browser/blocker", binaryMessenger: registrar.messenger)
    let instance = ContentBlockerPlugin(registrar: registrar)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = (args["id"] as? NSNumber)?.int64Value
    switch call.method {
    case "setBlocklist":
      compile(domains: args["domains"] as? [String] ?? [], result: result)
    case "attach":
      guard let id = id, let registry = ContentBlockerPlugin.pluginRegistry,
        let webView = FWFWebViewFlutterWKWebViewExternalAPI.webView(
          forIdentifier: id, withPluginRegistry: registry)
      else {
        result(false)
        return
      }
      webViews[id] = webView
      apply(id)
      result(true)
    case "configure":
      if let id = id {
        enabled[id] = args["enabled"] as? Bool ?? true
        apply(id)
      }
      result(true)
    case "detach":
      if let id = id {
        webViews.removeValue(forKey: id)
        enabled.removeValue(forKey: id)
      }
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func apply(_ id: Int64) {
    guard let webView = webViews[id], let list = ruleList else { return }
    let controller = webView.configuration.userContentController
    controller.remove(list)
    if enabled[id] ?? true {
      controller.add(list)
    }
  }

  private func compile(domains: [String], result: @escaping FlutterResult) {
    let rules: [[String: Any]] = domains.map { domain -> [String: Any] in
      let escaped = domain.lowercased().replacingOccurrences(of: ".", with: "\\.")
      let trigger: [String: Any] = [
        "url-filter": "^[^:]+://+([^:/]+\\.)?\(escaped)[:/]",
        "load-type": ["third-party"],
      ]
      let action: [String: Any] = ["type": "block"]
      return ["trigger": trigger, "action": action]
    }
    guard let data = try? JSONSerialization.data(withJSONObject: rules),
      let json = String(data: data, encoding: .utf8)
    else {
      result(false)
      return
    }
    WKContentRuleListStore.default().compileContentRuleList(
      forIdentifier: "GuardBrowserTrackers", encodedContentRuleList: json
    ) { [weak self] list, _ in
      DispatchQueue.main.async {
        guard let self = self, let list = list else {
          result(false)
          return
        }
        self.ruleList = list
        for id in self.webViews.keys {
          self.apply(id)
        }
        result(true)
      }
    }
  }
}
