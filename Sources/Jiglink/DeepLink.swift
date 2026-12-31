import Foundation

/// How sure Jiglink is that this link is this person's.
public enum MatchType: String, Sendable, Codable, Equatable {
  /// The link opened the app.
  case direct
  /// Through the install referrer (Android).
  case referrer
  /// The person carried it here: the paste button, or the clipboard.
  case exact
  /// Signals agreed. Sensitive values are left out.
  case bestEffort = "best_effort"
  /// A later server's word for something this version does not know.
  case unknown

  public init(from decoder: Decoder) throws {
    let word = try decoder.singleValueContainer().decode(String.self)
    self = MatchType(rawValue: word) ?? .unknown
  }
}

/// A link that reached this app.
public struct DeepLink: Sendable, Equatable, Codable {
  /// The link's address, without anything that identifies the tap.
  public let url: String
  /// Everything the link carries.
  public let data: [String: String]
  public let matchType: MatchType
  /// The app was never started before.
  public let isFirstSession: Bool
  /// Names of values that were left out, because the match is not certain.
  public let withheld: [String]
  /// When it was tapped, by Jiglink's clock; nil for a link that opened the app directly.
  public let clickedAt: Date?
  public let secondsSinceClick: Int?
  /// Best-effort only: how many signals agreed.
  public let signalsAgreed: Int?
  /// The link's structured data, nested as it was saved (M3); nil when it has none. A part that was left out is named in
  /// `withheld` by its path, like `invite.token`.
  public let structured: [String: JSONValue]?

  /// A link as its own address says it, while the server does not answer.
  init(address: String, data: [String: String], isFirstSession: Bool) {
    url = address
    self.data = data
    matchType = .direct
    self.isFirstSession = isFirstSession
    withheld = []
    clickedAt = nil
    secondsSinceClick = nil
    signalsAgreed = nil
    structured = nil
  }

  /// The link in Branch's words, for an app that read those before: everything it carries, control keys included, and
  /// Branch's flags.
  public var branchParameters: [String: any Sendable] {
    var parameters: [String: any Sendable] = data
    parameters["+clicked_branch_link"] = true
    parameters["+is_first_session"] = isFirstSession
    parameters["+match_guaranteed"] = [.direct, .referrer, .exact].contains(matchType)
    parameters["~referring_link"] = url
    if let clickedAt { parameters["+click_timestamp"] = Int(clickedAt.timeIntervalSince1970) }
    return parameters
  }

  /// What Branch says when a start brought no link.
  public static func branchParametersOfNone(isFirstSession: Bool) -> [String: any Sendable] {
    ["+clicked_branch_link": false, "+is_first_session": isFirstSession]
  }

  enum CodingKeys: String, CodingKey {
    case url, data, matchType, withheld, clickedAt, secondsSinceClick, signalsAgreed, structured
    case isFirstSession = "firstSession"
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    url = try values.decode(String.self, forKey: .url)
    data = try values.decode([String: String].self, forKey: .data)
    matchType = try values.decode(MatchType.self, forKey: .matchType)
    isFirstSession = try values.decode(Bool.self, forKey: .isFirstSession)
    withheld = try values.decodeIfPresent([String].self, forKey: .withheld) ?? []
    clickedAt = try values.decodeIfPresent(String.self, forKey: .clickedAt).flatMap(DeepLink.date)
    secondsSinceClick = try values.decodeIfPresent(Int.self, forKey: .secondsSinceClick)
    signalsAgreed = try values.decodeIfPresent(Int.self, forKey: .signalsAgreed)
    // Anything but an object is a later server's word, and ignored.
    structured = try? values.decodeIfPresent([String: JSONValue].self, forKey: .structured)
  }

  public func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(url, forKey: .url)
    try values.encode(data, forKey: .data)
    try values.encode(matchType, forKey: .matchType)
    try values.encode(isFirstSession, forKey: .isFirstSession)
    try values.encode(withheld, forKey: .withheld)
    try values.encodeIfPresent(clickedAt.map(DeepLink.text), forKey: .clickedAt)
    try values.encodeIfPresent(secondsSinceClick, forKey: .secondsSinceClick)
    try values.encodeIfPresent(signalsAgreed, forKey: .signalsAgreed)
    try values.encodeIfPresent(structured, forKey: .structured)
  }

  private static func formatter(_ fraction: Bool) -> ISO8601DateFormatter {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = fraction ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
    return formatter
  }

  private static func date(_ text: String) -> Date? { formatter(true).date(from: text) ?? formatter(false).date(from: text) }
  private static func text(_ date: Date) -> String { formatter(true).string(from: date) }
}

/// A value of a link's structured data: what JSON can say.
///
///     link.structured?["order"]?["items"]?[0]?["sku"]?.string
public enum JSONValue: Sendable, Equatable, Hashable, Codable {
  case string(String)
  /// A whole number.
  case integer(Int)
  /// Any other number.
  case number(Double)
  case bool(Bool)
  case array([JSONValue])
  case object([String: JSONValue])
  case null

  public init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer()
    if value.decodeNil() {
      self = .null
    } else if let bool = try? value.decode(Bool.self) {
      self = .bool(bool)
    } else if let integer = try? value.decode(Int.self) {
      self = .integer(integer)
    } else if let number = try? value.decode(Double.self) {
      self = .number(number)
    } else if let string = try? value.decode(String.self) {
      self = .string(string)
    } else if let array = try? value.decode([JSONValue].self) {
      self = .array(array)
    } else {
      self = .object(try value.decode([String: JSONValue].self))
    }
  }

  public func encode(to encoder: Encoder) throws {
    var value = encoder.singleValueContainer()
    switch self {
    case let .string(string): try value.encode(string)
    case let .integer(integer): try value.encode(integer)
    case let .number(number): try value.encode(number)
    case let .bool(bool): try value.encode(bool)
    case let .array(array): try value.encode(array)
    case let .object(object): try value.encode(object)
    case .null: try value.encodeNil()
    }
  }

  /// A member of an object; nil for anything else.
  public subscript(name: String) -> JSONValue? {
    if case let .object(object) = self { return object[name] }
    return nil
  }

  /// An item of an array; nil for anything else, and outside it.
  public subscript(index: Int) -> JSONValue? {
    if case let .array(array) = self, array.indices.contains(index) { return array[index] }
    return nil
  }

  public var string: String? { if case let .string(string) = self { return string } else { return nil } }
  public var bool: Bool? { if case let .bool(bool) = self { return bool } else { return nil } }
  /// A whole number, also one that was written with a fraction of zero.
  public var integer: Int? {
    switch self {
    case let .integer(integer): return integer
    case let .number(number): return number.rounded() == number ? Int(exactly: number) : nil
    default: return nil
    }
  }
  public var number: Double? {
    switch self {
    case let .integer(integer): return Double(integer)
    case let .number(number): return number
    default: return nil
    }
  }
  public var array: [JSONValue]? { if case let .array(array) = self { return array } else { return nil } }
  public var object: [String: JSONValue]? { if case let .object(object) = self { return object } else { return nil } }

  /// As `JSONSerialization` gives it: `String`, `NSNumber`, `[Any]`, `[String: Any]` and `NSNull`.
  public var foundation: Any {
    switch self {
    case let .string(string): return string
    case let .integer(integer): return NSNumber(value: integer)
    case let .number(number): return NSNumber(value: number)
    case let .bool(bool): return NSNumber(value: bool)
    case let .array(array): return array.map(\.foundation)
    case let .object(object): return object.mapValues(\.foundation)
    case .null: return NSNull()
    }
  }
}
