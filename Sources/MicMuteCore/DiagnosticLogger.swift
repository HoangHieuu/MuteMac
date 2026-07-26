import CryptoKit
import Foundation
import OSLog

public enum DiagnosticLevel: String, Codable, Sendable { case info, warning, error }

public struct DiagnosticRecord: Codable, Equatable, Sendable {
  public let timestamp: Date
  public let level: DiagnosticLevel
  public let category: String
  public let event: String
  public let deviceIdentifierHash: String?
  public let fields: [String: String]

  public init(
    timestamp: Date = Date(),
    level: DiagnosticLevel,
    category: String,
    event: String,
    deviceIdentifierHash: String? = nil,
    fields: [String: String] = [:]
  ) {
    self.timestamp = timestamp
    self.level = level
    self.category = category
    self.event = event
    self.deviceIdentifierHash = deviceIdentifierHash
    self.fields = fields
  }
}

public actor DiagnosticLogger {
  public static let shared = DiagnosticLogger()
  private static let allowedFieldKeys: Set<String> = [
    "action", "state", "mechanism", "latencyMs", "error", "reason",
  ]

  private let logger = Logger(subsystem: "app.micmute", category: "runtime")
  private let capacity: Int
  private var records: [DiagnosticRecord] = []

  public init(capacity: Int = 500) {
    self.capacity = max(1, capacity)
  }

  public func record(
    _ event: String,
    level: DiagnosticLevel = .info,
    category: String,
    deviceUID: String? = nil,
    fields: [String: String] = [:]
  ) {
    let safeCategory = sanitize(category)
    let safeEvent = sanitize(event)
    let safeFields = Dictionary(
      uniqueKeysWithValues:
        fields
        .filter { Self.allowedFieldKeys.contains($0.key) }
        .prefix(12)
        .map { (sanitize($0.key), sanitize($0.value)) })
    let record = DiagnosticRecord(
      level: level,
      category: safeCategory,
      event: safeEvent,
      deviceIdentifierHash: deviceUID.map(Self.hash),
      fields: safeFields
    )
    records.append(record)
    if records.count > capacity { records.removeFirst(records.count - capacity) }
    logger.log(
      level: osLogLevel(level), "[\(safeCategory, privacy: .public)] \(safeEvent, privacy: .public)"
    )
  }

  public func snapshot() -> [DiagnosticRecord] { records }

  public func exportText(appVersion: String, systemDescription: String) -> String {
    let formatter = ISO8601DateFormatter()
    var lines = [
      "MicMute local diagnostics",
      "App: \(sanitize(appVersion))",
      "System: \(sanitize(systemDescription))",
      "Generated: \(formatter.string(from: Date()))",
      "Privacy: no audio, typed text, application content, URLs, or meeting data is recorded.",
      "",
    ]
    lines += records.map { record in
      let fields = record.fields.sorted { $0.key < $1.key }
        .map { "\($0.key)=\($0.value)" }.joined(separator: " ")
      let device = record.deviceIdentifierHash.map { " device=\($0)" } ?? ""
      return
        "\(formatter.string(from: record.timestamp)) [\(record.level.rawValue)] \(record.category).\(record.event)\(device) \(fields)"
    }
    return lines.joined(separator: "\n") + "\n"
  }

  public static func hash(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
  }

  private func sanitize(_ value: String) -> String {
    String(
      String(
        value.unicodeScalars.filter { scalar in
          scalar.value >= 32 && scalar.value != 127
        }
      ).prefix(160))
  }

  private func osLogLevel(_ level: DiagnosticLevel) -> OSLogType {
    switch level {
    case .info: .info
    case .warning: .default
    case .error: .error
    }
  }
}
