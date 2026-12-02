// The channel between native iOS code and Flutter (lib/services/platform_bridge.dart).
//  Native → Flutter: "reload" after an App Intent wrote the database; "command" to run a command (e.g. open:switch).
//  Flutter → native: "takePendingCommand" (a command an intent left before Flutter was listening), "threadChanged".
import AppIntents
import Flutter
import Foundation

final class KalachakraBridge {
  static let shared = KalachakraBridge()
  private var channel: FlutterMethodChannel?
  private let pendingKey = "kalachakra.pendingCommand"

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "app.kalachakra/native", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(nil) }
      switch call.method {
      case "takePendingCommand":
        let c = UserDefaults.standard.string(forKey: self.pendingKey)
        UserDefaults.standard.removeObject(forKey: self.pendingKey)
        result(c)
      case "threadChanged":
        if #available(iOS 16.0, *) { KalachakraShortcuts.updateAppShortcutParameters() }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  func reloadFlutter() {
    channel?.invokeMethod("reload", arguments: nil)
  }

  /// Hand a command to Flutter now if it is listening; otherwise keep it until Flutter asks (on start or resume).
  func deliver(command: String) {
    UserDefaults.standard.set(command, forKey: pendingKey)
    channel?.invokeMethod("command", arguments: command) { [weak self] _ in
      guard let self = self else { return }
      // Delivered: Flutter ran it, so it must not run again on resume.
      UserDefaults.standard.removeObject(forKey: self.pendingKey)
    }
  }
}
