import Foundation

/// Parsing degli ack inviati dall'iPhone (`ios/Runner/AppDelegate.swift`):
/// `ackSessionId` (String, fast path via `sendMessage`) e `ackSessionIds`
/// ([String], fallback cumulativo via `updateApplicationContext`). Estratto
/// da `TransferManager` per essere testabile senza WatchConnectivity (N5).
public enum AckParser {
  public static func sessionIds(from payload: [String: Any]) -> [String] {
    var out: [String] = []
    if let one = payload["ackSessionId"] as? String { out.append(one) }
    if let many = payload["ackSessionIds"] as? [String] { out.append(contentsOf: many) }
    var seen = Set<String>()
    return out.filter { seen.insert($0).inserted }
  }
}
