import Foundation

enum JSON {
  static func object(_ value: Any?) -> [String: Any]? {
    if let dictionary = value as? [String: Any] { return dictionary }
    if let dictionary = value as? NSDictionary {
      var result: [String: Any] = [:]
      for (key, item) in dictionary {
        if let key = key as? String { result[key] = item }
      }
      return result
    }
    return nil
  }

  static func array(_ value: Any?) -> [Any]? {
    value as? [Any] ?? (value as? NSArray).map { Array($0) }
  }

  static func string(_ value: Any?) -> String? {
    value as? String
  }

  static func bool(_ value: Any?) -> Bool? {
    if let flag = value as? Bool { return flag }
    if let number = value as? NSNumber { return number.boolValue }
    return nil
  }

  static func int(_ value: Any?) -> Int? {
    if let number = value as? Int { return number }
    if let number = value as? Double { return Int(number) }
    if let number = value as? NSNumber { return number.intValue }
    return nil
  }

  static func encode(_ value: Any) throws -> Data {
    try JSONSerialization.data(withJSONObject: value, options: [])
  }

  static func encodeString(_ value: Any) throws -> String {
    let data = try encode(value)
    guard let text = String(data: data, encoding: .utf8) else {
      throw AppError("Could not encode JSON as UTF-8.")
    }
    return text
  }

  static func decode(_ data: Data) throws -> Any {
    try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
  }

  static func decodeString(_ text: String) throws -> Any {
    guard let data = text.data(using: .utf8) else {
      throw AppError("Could not read JSON text.")
    }
    return try decode(data)
  }
}

struct AppError: LocalizedError, Sendable {
  let message: String

  init(_ message: String) {
    self.message = message
  }

  var errorDescription: String? { message }
}

enum UUIDString {
  static func make() -> String {
    UUID().uuidString.lowercased()
  }
}
