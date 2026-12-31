import Foundation

/// What `validateIntegration` looks at, and what it finds wrong. For a developer, never for the app's own decisions.
struct Integration: Sendable {
  let key: String
  let host: String
  var linkDomains: [String] = []
  let bundleIdentifier: String
  let transport: Transport

  func problems() async -> [String] {
    var found: [String] = []
    let isKey = key.range(of: "^jig_pk_(live|test)_[A-Za-z0-9_-]{20,}$", options: .regularExpression) != nil
    if !isKey {
      found.append("The key is not an SDK key: it starts with jig_pk_live_ or jig_pk_test_. A secret key never belongs into an app.")
    }
    guard Address.isHost(host) else {
      return found + ["The host is not a host: give it as myapp.jiglink.app, without https:// and without a path."]
    }

    let own = [host, Address.alternate(of: host)]
    for name in own { found += await association(of: name) }
    found += await keyProblems()

    for text in linkDomains {
      let name = Address.domain(of: text)
      guard Address.isHost(name) else {
        found.append("\"\(text)\" in linkDomains is not a domain, and no link on it is taken: give it as go.example.com.")
        continue
      }
      if own.contains(name) { continue }
      let problems = await association(of: name)
      found += problems
      // A key of another kind is never sent to a host that may be anybody's.
      if problems.isEmpty, isKey { found += await domainProblems(of: name) }
    }
    return found
  }

  /// A domain that names the app and is not the project's is the app's own website: its links would be taken from the app.
  private func domainProblems(of name: String) async -> [String] {
    switch await askWithNothing(name) {
    case nil, 422, 429, .some(500...): return []
    case 401: return ["\(name) is in linkDomains, and the key does not belong to it: is it the domain of another environment?"]
    default: return ["\(name) is in linkDomains, and no project answers on it: name the project's custom domain, and no other."]
    }
  }

  private func association(of name: String) async -> [String] {
    guard let url = URL(string: "https://\(name)/.well-known/apple-app-site-association") else { return [] }
    guard let answer = try? await transport.send(URLRequest(url: url)) else { return ["\(name) does not answer."] }
    guard answer.status == 200 else { return ["\(name) has no association file: is the host the project's?"] }
    return Self.appIDs(in: answer.data).contains { $0.hasSuffix(".\(bundleIdentifier)") }
      ? []
      : ["The association file of \(name) does not name \(bundleIdentifier): add the app, with its team id, to the project."]
  }

  private func keyProblems() async -> [String] {
    switch await askWithNothing(host) {
    case 401: return ["The key does not belong to \(host)."]
    case 404: return ["No project answers on \(host)."]
    default: return []
    }
  }

  /// An empty request is refused with 422 where the key is right: nothing is looked up or counted.
  private func askWithNothing(_ name: String) async -> Int? {
    guard let url = URL(string: "https://\(name)/_jig/v1/resolve") else { return nil }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(key, forHTTPHeaderField: "x-jiglink-key")
    request.httpBody = Data("{}".utf8)
    return try? await transport.send(request).status
  }

  private struct File: Decodable {
    struct Links: Decodable { let details: [Detail] }
    struct Detail: Decodable { let appIDs: [String]? }
    let applinks: Links
  }

  static func appIDs(in data: Data) -> [String] {
    (try? JSONDecoder().decode(File.self, from: data))?.applinks.details.flatMap { $0.appIDs ?? [] } ?? []
  }
}
