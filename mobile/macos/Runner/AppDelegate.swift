import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationWillFinishLaunching(_ notification: Notification) {
    let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "island"
    for item in NSApp.mainMenu?.items.first?.submenu?.items ?? [] {
      item.title = item.title.replacingOccurrences(of: "APP_NAME", with: name)
    }
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
