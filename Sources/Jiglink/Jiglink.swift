import Foundation

#if canImport(UIKit)
  import UIKit
#endif

/// Jiglink's deep links: the link that opened the app, and the one that was tapped before it was installed.
///
///     Jiglink.configure(key: "jig_pk_live_…", host: "myapp.jiglink.app")
///     Jiglink.shared.start { link in … }
///
/// Pass on what the system hands to the app: `handle(userActivity:)` and `handle(url:)`.
@MainActor
public final class Jiglink {
  public nonisolated static let name = "ios"
  public nonisolated static let version = "0.1.1"
  public static let shared = Jiglink()

  public struct Options: Sendable {
    /// Seconds until the app is told that there is no link yet. A later one is still delivered.
    public var timeout: Double = 5
    /// Off: the paste button asks. On: the SDK reads the clipboard itself at the first launch, when there is a web address
    /// on it, and iOS asks the person before the app has shown anything.
    public var readsClipboard = false
    /// The environment's custom domains, like `["go.example.com"]`: their links are this project's too. Only a domain named
    /// here is taken, exactly as it is, because the app may have web links of its own.
    public var linkDomains: [String] = []
    /// Off: a link that opened the app waits until Jiglink answers. On: when Jiglink does not answer within two seconds, or
    /// the phone has no network, a long link (one that carries its values in its address and has no code) is delivered from
    /// its address. Jiglink hears of the opening later, and the app does not hear the link again. Leave it off where the
    /// project requires signed links: a signature is checked by Jiglink alone.
    public var deliversFromAddress = false

    public init() {}
  }

  private static var wrapper: Engine.Wrapper?

  private var engine: Engine?
  private var configuration: Engine.Configuration?
  private var hosts: Set<String> = []
  private var options = Options()
  /// Links that the system handed over before `start`, in order.
  private var openedWith: [URL] = []
  private var started = false
  private var watching = false

  private init() {}

  /// Flutter's and React Native's packages name themselves here before `configure`: their code calls this SDK, and the
  /// project's owner looks for theirs in the dashboard. Not for apps.
  @_spi(JiglinkWrapper) public static func wrapped(by name: String, version: String) {
    wrapper = .init(name: name, version: version)
  }

  /// Once, as early as possible and before `handle`. `host` is the project's: `<project>.jiglink.app`.
  public static func configure(key: String, host: String, options: Options = Options()) {
    shared.configure(
      Engine.Configuration(
        key: key,
        host: host.lowercased(),
        appIdentifier: Bundle.main.bundleIdentifier ?? "unknown",
        appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
        timeout: options.timeout,
        linkDomains: options.linkDomains,
        wrapper: wrapper,
        deliversFromAddress: options.deliversFromAddress
      ),
      options: options
    )
  }

  private func configure(_ configuration: Engine.Configuration, options: Options) {
    self.options = options
    hosts = configuration.hosts
    self.configuration = configuration
    engine = Engine(
      configuration,
      transport: SessionTransport(),
      storage: DefaultsStorage(),
      timing: SystemTiming(),
      signals: { await Signals.read() }
    )
  }

  /// Every link from now on, the deferred one included. Called with `nil` once when this start brought none.
  public func start(onLink: @escaping @MainActor @Sendable (DeepLink?) -> Void) {
    guard let engine else { return Self.say("configure(key:host:) comes before start") }
    let opened = openedWith
    openedWith = []
    started = true
    Task {
      let pasted = opened.isEmpty && options.readsClipboard ? await readClipboard() : nil
      await engine.start(openedWith: opened.first, pasted: pasted) { link in await onLink(link) }
      for url in opened.dropFirst() { await engine.open(url) }
    }
    watchForReturn()
  }

  /// True when the address is this project's and was taken.
  @discardableResult
  public func handle(url: URL) -> Bool {
    guard let engine else {
      Self.say("configure(key:host:) comes before handle")
      return false
    }
    guard Address.belongs(url, to: hosts) else { return false }
    if started { Task { await engine.open(url) } } else { openedWith.append(url) }
    return true
  }

  @discardableResult
  public func handle(userActivity: NSUserActivity) -> Bool {
    guard userActivity.activityType == NSUserActivityTypeBrowsingWeb, let url = userActivity.webpageURL else { return false }
    return handle(url: url)
  }

  /// The data behind a link, for example one that was scanned. Nil when it is not a link of this project. Throws a
  /// `JiglinkError`.
  public func resolve(url: URL) async throws -> DeepLink? {
    try await engine?.resolve(url)
  }

  /// The first link this install ever received, and the last one.
  public func firstLink() async -> DeepLink? { await engine?.firstLink }
  public func latestLink() async -> DeepLink? { await engine?.latestLink }

  /// Whether to show a paste button: a young install that no link has reached, and a web address on the clipboard. Looks
  /// without asking the person and without reading.
  public func offersPaste() async -> Bool {
    #if canImport(UIKit)
      // Apple's button exists from iOS 16 on; before that there is nothing to offer.
      guard #available(iOS 16.0, *), let engine, await engine.mayBePasted else { return false }
      // The clipboard's service may not answer in the first moments of a start: asked once more.
      for attempt in 0..<2 {
        if attempt > 0 { try? await Task.sleep(nanoseconds: 700_000_000) }
        let patterns = try? await UIPasteboard.general.detectedPatterns(for: [\.probableWebURL])
        if patterns?.contains(\.probableWebURL) == true { return true }
        // Nothing there at all: no use in asking again.
        if patterns != nil, !UIPasteboard.general.hasStrings, !UIPasteboard.general.hasURLs { return false }
      }
      return false
    #else
      return false
    #endif
  }

  /// What the paste button brought. True when a link was delivered; anything that is not ours is not sent.
  @discardableResult
  public func accept(pasted text: String) async -> Bool {
    await engine?.accept(pasted: text) ?? false
  }

  /// Whether the paste button brought an address of this project, which `accept(pasted:)` takes. Anything else belongs to
  /// another service or to nobody: the app may hand it on, for example to the service Jiglink replaces.
  public func owns(pasted text: String) -> Bool { Address.owns(pasted: text, of: hosts) }

  /// This install's id: random, made at its first start, kept in the app's own storage. Enter it with a name under the
  /// project's Settings → Test devices, and the dashboard can reset this device to a first launch.
  public func installId() async -> String? { await engine?.installId }

  /// Only with a test key: the next start is a first launch again.
  public func resetForTesting() async {
    if await engine?.reset() != true { Self.say("resetForTesting works with a test key only") }
  }

  /// The person asks that what Jiglink holds about this install is erased: its record, its events' tie to it, a test
  /// device's entry, what waits for a match. When Jiglink took it, the SDK forgets this install's id, its first launch and
  /// its links: the next start is a first launch with a new install id, and this process asks nothing more. Throws a
  /// `JiglinkError` when Jiglink did not take it; then nothing is forgotten, and it may be asked again.
  public func eraseMyData() async throws {
    guard let engine else { throw JiglinkError.refused(code: "not_configured") }
    try await engine.erase()
  }

  /// What is misconfigured, in words for a developer; empty when nothing is. Asks the project's hosts. The one thing it cannot
  /// read is the app's own entitlement: Associated Domains has to list `applinks:` for the host, its alternate and each of
  /// `linkDomains`.
  public func validateIntegration() async -> [String] {
    guard let configuration else { return ["configure(key:host:) was not called."] }
    let found = await Integration(
      key: configuration.key, host: configuration.host, linkDomains: configuration.linkDomains,
      bundleIdentifier: configuration.appIdentifier, transport: SessionTransport()
    ).problems()
    for problem in found { Self.say(problem) }
    if let id = await engine?.installId { Self.say("This install's id, for the dashboard's test devices: \(id)") }
    return found
  }

  private static func say(_ text: String) { NSLog("%@", "Jiglink: \(text)") }

  /// Reads only where a web address is, and gives on only one of ours.
  private func readClipboard() async -> String? {
    #if canImport(UIKit)
      guard await offersPaste(), let text = UIPasteboard.general.string, Address.isToken(text, of: hosts) else { return nil }
      return text
    #else
      return nil
    #endif
  }

  /// What could not be sent is sent when the app comes back to the front: by then there often is a network.
  private func watchForReturn() {
    #if canImport(UIKit)
      if watching { return }
      watching = true
      NotificationCenter.default.addObserver(
        forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
      ) { _ in
        Task { @MainActor in await Jiglink.shared.engine?.resume() }
      }
    #endif
  }
}
