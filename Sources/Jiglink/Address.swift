import Foundation

/// Which addresses are this project's.
enum Address {
  /// The project's host, its alternate, and the environment's own domains as the app names them. A domain is
  /// taken exactly: it has no alternate of its own. What is no domain is left out, and `validateIntegration` says so.
  static func hosts(of host: String, and linkDomains: [String] = []) -> Set<String> {
    Set([host, alternate(of: host)] + linkDomains.map(domain(of:)).filter(isHost))
  }

  /// By its host, whatever the scheme: the app's own scheme carries the same address. Plain http is never ours.
  static func belongs(_ url: URL, to hosts: Set<String>) -> Bool {
    guard let given = url.host?.lowercased(), let scheme = url.scheme?.lowercased(), scheme != "http" else { return false }
    return hosts.contains(given)
  }

  /// What the Bridge page copies: `https://<host>/_jig/c/<token>`.
  static func isToken(_ text: String, of hosts: Set<String>) -> Bool {
    guard text.count <= 4096, let url = URL(string: text), url.scheme?.lowercased() == "https" else { return false }
    return belongs(url, to: hosts) && url.path.hasPrefix("/_jig/c/")
  }

  /// Whatever the paste button brought that is an address of the project, a token or not: it is never handed on.
  static func owns(pasted text: String, of hosts: Set<String>) -> Bool {
    guard text.count <= 4096, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
    return belongs(url, to: hosts)
  }

  /// What a long link says by itself, read as the server reads it: its values, and its address
  /// without what is ours. Nil for a link with a code, which only the server knows, and for one that says nothing.
  static func carried(by address: String, host: String, linkDomains: [String]) -> (url: String, data: [String: String])? {
    let parts = address.prefix { $0 != "#" }.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2, let start = parts[0].range(of: "://") else { return nil }
    let place = parts[0][start.upperBound...]
    let slash = place.firstIndex(of: "/") ?? place.endIndex
    // An address of the web always has a path; the app's own scheme says it or has none.
    let path = place[slash...]
    guard path == "/" || (path.isEmpty && parts[0][..<start.lowerBound].lowercased() == "https") else { return nil }

    var data: [String: String] = [:]
    var written: [String] = []
    for part in parts[1].utf8.prefix(longestQuery).split(separator: UInt8(ascii: "&")) {
      let pair = part.split(separator: UInt8(ascii: "="), maxSplits: 1, omittingEmptySubsequences: false)
      let (name, value) = (decoded(pair[0]), pair.count == 2 ? decoded(pair[1]) : "")
      // The first value of a name counts.
      if name.isEmpty || ours.contains(name) || data[name] != nil { continue }
      if data.count == mostValues { break }
      data[name] = value
      written.append("\(encoded(name))=\(encoded(value))")
    }
    if data.isEmpty { return nil }

    let given = place[..<slash].prefix { $0 != ":" }.lowercased()
    let shown = linkDomains.map(domain(of:)).contains(given) ? given : host
    return ("https://\(shown)/?\(written.joined(separator: "&"))", data)
  }

  /// The tap's token, our word for the address, the mark of a handover, a signature; and a name that no link needs.
  private static let ours: Set<String> = ["_jc", "_js", "_jh", "$sig", "__proto__"]
  private static let longestQuery = 16_384
  private static let mostValues = 100

  /// As a form is read: a plus is a space, and what encodes nothing stays as it is.
  private static func decoded(_ text: Substring.UTF8View.SubSequence) -> String {
    let bytes = Array(text)
    var read: [UInt8] = []
    var at = 0
    while at < bytes.count {
      if bytes[at] == UInt8(ascii: "%"), at + 2 < bytes.count, let high = digit(bytes[at + 1]), let low = digit(bytes[at + 2]) {
        read.append(high * 16 + low)
        at += 3
      } else {
        read.append(bytes[at] == UInt8(ascii: "+") ? UInt8(ascii: " ") : bytes[at])
        at += 1
      }
    }
    return String(decoding: read, as: UTF8.self)
  }

  private static func digit(_ byte: UInt8) -> UInt8? {
    Character(UnicodeScalar(byte)).hexDigitValue.map(UInt8.init)
  }

  /// As a form is written.
  private static func encoded(_ text: String) -> String {
    text.utf8.map { byte in
      switch byte {
      case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
        UInt8(ascii: "*"), UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"):
        return String(UnicodeScalar(byte))
      case UInt8(ascii: " "): return "+"
      default: return String(format: "%%%02X", byte)
      }
    }.joined()
  }

  /// `myapp.jiglink.app` and `myapp-alternate.jiglink.app` are one project.
  static func alternate(of host: String) -> String {
    guard let dot = host.firstIndex(of: ".") else { return host }
    let name = host[..<dot]
    return name.hasSuffix("-alternate") ? "\(name.dropLast(10))\(host[dot...])" : "\(name)-alternate\(host[dot...])"
  }

  /// A domain as it was written, perhaps copied as an address: in lower case, without `https://` and without a path.
  static func domain(of text: String) -> String {
    let name = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      .replacingOccurrences(of: "^https?://", with: "", options: .regularExpression)
    return String(name.prefix { $0 != "/" })
  }

  static func isHost(_ name: String) -> Bool {
    name.range(of: "\\A[a-z0-9-]+(\\.[a-z0-9-]+)+\\z", options: .regularExpression) != nil
  }
}
