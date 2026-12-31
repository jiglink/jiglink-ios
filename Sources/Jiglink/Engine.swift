import Foundation

/// Why Jiglink did not answer.
public enum JiglinkError: Error, Equatable, Sendable {
  /// No network, or the server has a problem: worth another try.
  case unavailable
  /// The server refused: another try gives the same. The code is Jiglink's, like `sdk.key_invalid`.
  case refused(code: String)
}

/// The SDK without the system around it: what is asked, when, and what reaches the app.
///
/// It contacts Jiglink only at the first launch, when a link opens the app, and when the app asks (`resolve`, a paste).
/// An ordinary launch sends nothing.
actor Engine {
  struct Configuration: Sendable {
    let key: String
    let host: String
    let appIdentifier: String
    let appVersion: String?
    /// How long the first answer may take before the app is told there is none yet.
    let timeout: Double
    /// The environment's own domains for links, as the app names them.
    var linkDomains: [String] = []
    /// The framework's package around this SDK, which says so itself; none in a native app.
    var wrapper: Wrapper?
    /// While the server does not answer, a long link that opened the app is delivered from its own address.
    var deliversFromAddress = false

    /// Every host whose addresses are this project's. The host alone is asked.
    var hosts: Set<String> { Address.hosts(of: host, and: linkDomains) }
  }

  /// As the protocol says it: `{"name": "flutter", "version": "0.1.0"}`.
  struct Wrapper: Encodable, Sendable { let name: String; let version: String }

  typealias Failure = JiglinkError

  enum Keys {
    static let install = "com.jiglink.install"
    static let began = "com.jiglink.began"
    static let launched = "com.jiglink.launched"
    static let first = "com.jiglink.first"
    static let latest = "com.jiglink.latest"
    static let waiting = "com.jiglink.waiting"
    /// The key and the host a first start was refused with, and the server's code: `<key> <host> <code>`.
    static let refused = "com.jiglink.refused"
    static let all = [install, began, launched, first, latest, waiting, refused]
  }

  /// A link that could not be sent: no more of them are kept than a person can have tapped.
  private static let mostWaiting = 20
  /// How long a person may bring a link along after the first start; the server's own window is the same.
  private static let pasteWindow: Double = 7 * 24 * 3600
  /// How long the server may take before a long link is delivered from its own address, where the app asked for that.
  private static let patience: Double = 2

  private let configuration: Configuration
  private let hosts: Set<String>
  private let transport: Transport
  private let storage: Storage
  private let timing: Timing
  private let signals: @Sendable () async -> [String: String]
  /// A line for the developer, in the device's log.
  private let say: @Sendable (String) -> Void
  /// This process heard a refusal and said so.
  private var saidRefused = false

  private var listener: (@Sendable (DeepLink?) async -> Void)?
  /// Links that arrived before the app listened.
  private var queue: [DeepLink] = []
  /// This start was answered: with a link, or with "none".
  private var answered = false
  private var looking = false
  /// Opening addresses that could not be sent yet; they survive the end of the process.
  private var waiting: [Opening]
  /// Those of them that are on their way right now.
  private var sending: [Opening] = []
  /// Who waits until none is.
  private var idlers: [CheckedContinuation<Void, Never>] = []
  /// The server said this test device starts over (its reset in the dashboard), or the install was erased: the next process
  /// is a first launch, and this one marks nothing and looks for nothing more.
  private var startedOver = false

  /// A link that opened the app, until the server has answered for it. Two taps on one link are two of these.
  final class Opening: Codable {
    let url: String
    /// The app had never been started before.
    let first: Bool
    /// The app has it, from its address: the server still hears of the opening, and its answer is not a second link.
    var delivered: Bool?

    init(url: String, first: Bool) { self.url = url; self.first = first }
  }

  init(
    _ configuration: Configuration, transport: Transport, storage: Storage, timing: Timing,
    signals: @escaping @Sendable () async -> [String: String],
    say: @escaping @Sendable (String) -> Void = { NSLog("%@", "Jiglink: \($0)") }
  ) {
    self.configuration = configuration
    self.say = say
    hosts = configuration.hosts
    self.transport = transport
    self.storage = storage
    self.timing = timing
    self.signals = signals
    waiting = Self.read([Opening].self, storage.string(Keys.waiting)) ?? []
    if storage.string(Keys.began) == nil { storage.set(String(timing.now()), Keys.began) }
  }

  // MARK: - What the app asks for

  var firstLink: DeepLink? { Self.read(DeepLink.self, storage.string(Keys.first)) }
  var latestLink: DeepLink? { Self.read(DeepLink.self, storage.string(Keys.latest)) }

  /// No start of this install was answered by Jiglink yet, under this key's environment: a release build with the live key
  /// over a debug build with the test key is the live environment's first launch. `1`: answered, by an SDK before 2026-12-21.
  var isFirstLaunch: Bool {
    guard let launched = storage.string(Keys.launched) else { return true }
    return launched != "1" && launched != environment
  }

  private var environment: String { configuration.key.hasPrefix("jig_pk_test_") ? "test" : "live" }

  /// What the server's refusal of a first start is kept under: final for this key and this host, not for mended ones.
  private var refusedAs: String { "\(configuration.key) \(configuration.host) " }

  /// A first launch that may be asked about: not one the server refused with this key and host.
  private var looksAtFirstLaunch: Bool {
    guard isFirstLaunch else { return false }
    guard let refused = storage.string(Keys.refused), refused.hasPrefix(refusedAs) else { return true }
    sayRefused(String(refused.dropFirst(refusedAs.count)))
    return false
  }

  /// Once a process, loudly: a refusal is always a mistake of the app's set-up, and nothing else would say so.
  private func sayRefused(_ code: String) {
    if saidRefused { return }
    saidRefused = true
    say(
      "the server refused this app's start (\(code)): is \(configuration.key.prefix(16))… the SDK key of \(configuration.host)? "
        + "Nothing more is asked with this key and host; mend them and start the app again.")
  }

  /// The server refused: final for this key and host, and the first launch is not used up.
  private func refused(_ error: Error) {
    guard !startedOver, case let .refused(code) = error as? Failure else { return }
    if isFirstLaunch { storage.set(refusedAs + code, Keys.refused) }
    sayRefused(code)
  }

  /// The person may still bring a link along: none has arrived, and the install is young.
  var mayBePasted: Bool {
    guard firstLink == nil, let began = storage.string(Keys.began).flatMap(Double.init) else { return false }
    return timing.now() - began < Self.pasteWindow
  }

  /// Made at the first start and kept in the app's own storage; gone with the app.
  var installId: String {
    if let id = storage.string(Keys.install) { return id }
    let id = UUID().uuidString.lowercased()
    storage.set(id, Keys.install)
    return id
  }

  /// Attaches the app's listener, delivers what is waiting, and looks for a deferred link at the first launch.
  /// `openedWith`: the link that started the app. `pasted`: an address of ours that the app may read by itself.
  func start(openedWith url: URL?, pasted: String?, listener: @escaping @Sendable (DeepLink?) async -> Void) async {
    self.listener = listener
    while !queue.isEmpty {
      answered = true
      await listener(queue.removeFirst())
    }

    let waits = !waiting.isEmpty
    if let url {
      await withDeadline { await self.open(url) }
    } else {
      await withDeadline {
        // SwiftUI hands over the link that opened the app after the first view appeared, which may be after this call: it
        // has a moment to come, and then the time to be answered, before the app hears that there is none.
        async let moment: Void = self.timing.moment()
        if waits { await self.resume() } else { await self.lookAtFirstLaunch(pasted) }
        await moment
        await self.idle()
      }
    }

    await answerNone()
  }

  private func lookAtFirstLaunch(_ pasted: String?) async {
    if looksAtFirstLaunch { await look(token: pasted.map { Token(source: "clipboard", value: $0) }) }
  }

  /// Until no link that opened the app is on its way.
  private func idle() async {
    if !sending.isEmpty { await withCheckedContinuation { idlers.append($0) } }
  }

  /// A link opened the app.
  func open(_ url: URL) async {
    guard Address.belongs(url, to: hosts) else { return }
    let address = url.absoluteString
    // Tapped again because nothing came of it: still one link.
    let known = waiting.first { $0.url == address && $0.delivered != true && !isSending($0) }
    await send(known ?? Opening(url: address, first: isFirstLaunch && !startedOver))
  }

  /// The person pasted what the Bridge page copied. True when a link was delivered; anything that is not ours is not sent,
  /// and nothing is once a link has arrived (`mayBePasted`): each link once, however often the button is pressed.
  func accept(pasted text: String) async -> Bool {
    guard mayBePasted, Address.isToken(text, of: hosts) else { return false }
    return await look(token: Token(source: "clipboard", value: text))
  }

  /// What is behind a link, for example one that was scanned. Nothing is delivered or counted.
  func resolve(_ url: URL) async throws -> DeepLink? {
    guard Address.belongs(url, to: hosts) else { return nil }
    if case let .link(link) = try await ask("resolve", ResolveBody(url: url.absoluteString)) { return link }
    return nil
  }

  /// The app came to the front again, or the network is back: what could not be sent is sent now.
  func resume() async {
    let openings = waiting
    for opening in openings where !isSending(opening) { await send(opening) }
    if openings.isEmpty, looksAtFirstLaunch, answered, !startedOver { await look(token: nil) }
  }

  /// With a test key only: the next start is a first launch. False when the key is another one.
  func reset() -> Bool {
    guard configuration.key.hasPrefix("jig_pk_test_") else { return false }
    for key in Keys.all { storage.set(nil, key) }
    storage.set(String(timing.now()), Keys.began)
    waiting = []
    queue = []
    answered = false
    return true
  }

  /// The person asked that what Jiglink holds about this install is erased. When the server took it, the install id, the
  /// first launch and the links are forgotten: the next start is a first launch with a new install id, and this process
  /// looks for nothing more. When it did not, nothing is forgotten, so that it can be asked again. Throws a `JiglinkError`.
  func erase() async throws {
    // An install that never made its id has nothing to erase anywhere.
    if storage.string(Keys.install) != nil { _ = try await exchange("erase", EraseBody()) }
    for key in Keys.all { storage.set(nil, key) }
    storage.set(String(timing.now()), Keys.began)
    // What is on its way to the app is this start's, and still reaches it; nothing of it is kept.
    waiting = []
    startedOver = true
  }

  // MARK: - Asking

  /// On the device until it was answered: a process that ends in between loses nothing.
  private func send(_ opening: Opening) async {
    if !isWaiting(opening) {
      waiting = (waiting + [opening]).suffix(Self.mostWaiting)
      keepWaiting()
    }
    sending.append(opening)
    let patience = watch(opening)
    defer {
      patience?.cancel()
      sending.removeAll { $0 === opening }
      if sending.isEmpty {
        for idler in idlers { idler.resume() }
        idlers = []
      }
    }

    do {
      let reply = try await exchange("open", OpenBody(url: opening.url, firstSession: opening.first))
      settle(opening)
      if case let .link(link) = reply.answer, opening.delivered != true { await deliver(link) }
      if reply.startOver { startOver() }
    } catch Failure.unavailable {
      await deliverFromAddress(opening)
    } catch {
      // Not asked again, and no answer to the first launch.
      settle(opening, answered: false)
      refused(error)
    }
  }

  private func isWaiting(_ opening: Opening) -> Bool { waiting.contains { $0 === opening } }
  private func isSending(_ opening: Opening) -> Bool { sending.contains { $0 === opening } }

  /// The server has a moment to answer; after that the address speaks, where it can and the app asked for it.
  private func watch(_ opening: Opening) -> Task<Void, Never>? {
    guard configuration.deliversFromAddress, opening.delivered != true else { return nil }
    // Always before the app would hear that there is no link.
    let seconds = min(Self.patience, configuration.timeout / 2)
    return Task { if await self.timing.deadline(seconds: seconds) { await self.deliverFromAddress(opening) } }
  }

  /// No answer. A long link carries its values itself; it stays among those the server still has to hear of.
  private func deliverFromAddress(_ opening: Opening) async {
    guard configuration.deliversFromAddress, opening.delivered != true, isWaiting(opening),
      let (url, data) = Address.carried(by: opening.url, host: configuration.host, linkDomains: configuration.linkDomains)
    else { return }
    opening.delivered = true
    keepWaiting()
    await deliver(DeepLink(address: url, data: data, isFirstSession: opening.first))
  }

  /// Answered. A link that opened the app answers the first launch too: there is nothing left to look for.
  private func settle(_ opening: Opening, answered: Bool = true) {
    waiting.removeAll { $0 === opening }
    keepWaiting()
    if answered { launched() }
  }

  /// This environment's first launch was answered.
  private func launched() {
    if startedOver { return }
    storage.set(environment, Keys.launched)
    storage.set(nil, Keys.refused)
  }

  /// The dashboard reset this test device (`startOver` in an answer to `open`): the next start is a first launch, with
  /// the same install id, so the device stays the project's test device. Nothing more is looked for in this process: the
  /// person is about to tap a link and start the app again.
  private func startOver() {
    for key in [Keys.launched, Keys.first, Keys.latest] { storage.set(nil, key) }
    storage.set(String(timing.now()), Keys.began)
    startedOver = true
  }

  /// Is there a link from before the install? True when one was delivered.
  @discardableResult
  private func look(token: Token?) async -> Bool {
    if looking { return false }
    looking = true
    defer { looking = false }

    do {
      var answer = try await ask("install", InstallBody(token: token))
      for _ in 0..<3 {
        guard case let .retry(seconds) = answer else { break }
        await timing.pause(seconds: Double(seconds))
        answer = try await ask("install", InstallBody(token: token))
      }
      // Signals are sent when the server asks for them, and only then.
      if case .offer = answer { answer = try await ask("match", MatchBody(signals: await signals())) }

      launched()
      guard case let .link(link) = answer else { return false }
      await deliver(link)
      return true
    } catch Failure.unavailable {
      // Not answered: the next start, or the network's return, asks again.
      return false
    } catch {
      refused(error)
      return false
    }
  }

  // MARK: - Delivery

  private func deliver(_ link: DeepLink) async {
    // After a start over, this process keeps nothing: the next start is a fresh install's.
    if !startedOver {
      if firstLink == nil { write(link, Keys.first) }
      write(link, Keys.latest)
    }
    if let listener {
      answered = true
      await listener(link)
    } else {
      queue.append(link)
    }
  }

  /// The app hears once per start that there is no link, and not at all if there was one.
  private func answerNone() async {
    if answered { return }
    answered = true
    await listener?(nil)
  }

  /// The work goes on after the deadline: a late link is delivered late, not lost.
  private func withDeadline(_ work: @escaping @Sendable () async -> Void) async {
    let seconds = configuration.timeout
    let timing = timing
    // A task of its own: cancelling the wait must not cancel the request.
    let task = Task { await work() }
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await task.value }
      group.addTask { if await timing.deadline(seconds: seconds) { await self.answerNone() } }
      await group.next()
      group.cancelAll()
    }
    await answerNone()
  }

  // MARK: - Storage

  private static func read<T: Decodable>(_ type: T.Type, _ text: String?) -> T? {
    text.flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
  }

  private func write<T: Encodable>(_ value: T, _ key: String) {
    storage.set((try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) }, key)
  }

  private func keepWaiting() {
    if waiting.isEmpty { storage.set(nil, Keys.waiting) } else { write(waiting, Keys.waiting) }
  }

  // MARK: - The protocol

  struct Token: Encodable, Sendable { let source: String; let value: String }
  struct InstallBody: Encodable, Sendable { let token: Token? }
  struct MatchBody: Encodable, Sendable { let signals: [String: String] }
  struct OpenBody: Encodable, Sendable { let url: String; let firstSession: Bool }
  struct ResolveBody: Encodable, Sendable { let url: String }
  /// The caller's fields, nothing more.
  struct EraseBody: Encodable, Sendable {}

  /// An answer, and whether the server said this test device starts over (protocol 1 grows: an older server never says it).
  struct Reply: Decodable, Sendable {
    let answer: Answer
    let startOver: Bool

    enum CodingKeys: String, CodingKey { case startOver }

    init(from decoder: Decoder) throws {
      answer = try Answer(from: decoder)
      // Only a plain `true` counts; anything else is a later server's word, and ignored.
      startOver = (try? decoder.container(keyedBy: CodingKeys.self).decode(Bool.self, forKey: .startOver)) ?? false
    }
  }

  enum Answer: Decodable, Sendable {
    case link(DeepLink)
    case none
    case retry(afterSeconds: Int)
    case offer
    /// A later server's word.
    case unknown

    enum CodingKeys: String, CodingKey { case status, link, afterSeconds }

    init(from decoder: Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      switch try values.decode(String.self, forKey: .status) {
      case "link": self = .link(try values.decode(DeepLink.self, forKey: .link))
      case "none": self = .none
      case "retry": self = .retry(afterSeconds: min(60, max(1, try values.decode(Int.self, forKey: .afterSeconds))))
      case "offer": self = .offer
      default: self = .unknown
      }
    }
  }

  private struct Envelope<Body: Encodable>: Encodable {
    struct Sdk: Encodable { let name = Jiglink.name; let version = Jiglink.version; let wrapper: Wrapper? }
    struct App: Encodable { let identifier: String; let version: String? }

    let sdk: Sdk
    let app: App
    let installId: String
    let body: Body

    enum CodingKeys: String, CodingKey { case `protocol`, sdk, platform, app, installId }

    func encode(to encoder: Encoder) throws {
      var values = encoder.container(keyedBy: CodingKeys.self)
      try values.encode(1, forKey: .protocol)
      try values.encode(sdk, forKey: .sdk)
      try values.encode("ios", forKey: .platform)
      try values.encode(app, forKey: .app)
      try values.encode(installId, forKey: .installId)
      try body.encode(to: encoder)
    }
  }

  private struct Problem: Decodable { let code: String? }

  private func ask<Body: Encodable & Sendable>(_ path: String, _ body: Body) async throws -> Answer {
    try await exchange(path, body).answer
  }

  private func exchange<Body: Encodable & Sendable>(_ path: String, _ body: Body) async throws -> Reply {
    guard let url = URL(string: "https://\(configuration.host)/_jig/v1/\(path)") else { throw Failure.refused(code: "host") }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(configuration.key, forHTTPHeaderField: "x-jiglink-key")
    request.httpBody = try JSONEncoder().encode(
      Envelope(
        sdk: .init(wrapper: configuration.wrapper),
        app: .init(identifier: configuration.appIdentifier, version: configuration.appVersion),
        installId: installId,
        body: body
      )
    )

    let answer: (data: Data, status: Int)
    do { answer = try await transport.send(request) } catch { throw Failure.unavailable }

    switch answer.status {
    case 200:
      guard let decoded = try? JSONDecoder().decode(Reply.self, from: answer.data) else { throw Failure.unavailable }
      return decoded
    case 400..<500 where answer.status != 408 && answer.status != 429:
      let code = (try? JSONDecoder().decode(Problem.self, from: answer.data))?.code
      throw Failure.refused(code: code ?? "http.\(answer.status)")
    default:
      throw Failure.unavailable
    }
  }
}
