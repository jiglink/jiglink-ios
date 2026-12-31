import Foundation

#if canImport(UIKit)
  import UIKit
#endif

/// What best-effort matching compares. Read only after the server offered it, because the project has it on for iOS.
enum Signals {
  @MainActor
  static func read() -> [String: String] {
    var signals = ["timeZone": TimeZone.current.identifier]
    if let language = Locale.preferredLanguages.first { signals["language"] = language }
    #if canImport(UIKit)
      let device = UIDevice.current
      signals["osVersion"] = device.systemVersion
      signals["model"] = device.model
      let screen = UIScreen.main
      signals["screen"] = "\(Int(screen.bounds.width))x\(Int(screen.bounds.height))@\(Int(screen.scale))"
    #endif
    return signals
  }
}
