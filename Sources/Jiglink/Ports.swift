import Foundation

/// What the engine needs from the outside, replaceable in tests.

/// Sends one request. Throws when there is no network.
protocol Transport: Sendable {
  func send(_ request: URLRequest) async throws -> (data: Data, status: Int)
}

/// The app's own storage. Nothing in it identifies the device or outlives the app.
protocol Storage: Sendable {
  func string(_ key: String) -> String?
  func set(_ value: String?, _ key: String)
}

/// The clock and waiting, replaceable so that a test does not wait.
protocol Timing: Sendable {
  /// Seconds since 1970 by the device's clock; only for what the app shows, never for a match.
  func now() -> Double
  func pause(seconds: Double) async
  /// True when the time has passed, false when the wait was cancelled.
  func deadline(seconds: Double) async -> Bool
  /// What the system needs to hand over the link that opened the app.
  func moment() async
}

struct SystemTiming: Timing {
  func now() -> Double { Date().timeIntervalSince1970 }
  func pause(seconds: Double) async { _ = await deadline(seconds: seconds) }
  func moment() async { await pause(seconds: 0.3) }
  func deadline(seconds: Double) async -> Bool {
    do {
      try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
      return true
    } catch {
      return false
    }
  }
}

struct SessionTransport: Transport {
  private let session: URLSession

  init() {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 10
    configuration.httpCookieStorage = nil
    configuration.urlCache = nil
    // The system adds the device's languages and model otherwise: signals nobody asked for.
    configuration.httpAdditionalHeaders = ["User-Agent": "jiglink-ios/\(Jiglink.version)", "Accept-Language": "en"]
    session = URLSession(configuration: configuration)
  }

  func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
    let (data, response) = try await session.data(for: request)
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
  }
}

struct DefaultsStorage: Storage, @unchecked Sendable {
  private let defaults = UserDefaults.standard

  func string(_ key: String) -> String? { defaults.string(forKey: key) }
  func set(_ value: String?, _ key: String) { defaults.set(value, forKey: key) }
}
