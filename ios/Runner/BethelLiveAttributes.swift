import ActivityKit

/// "We're live" on the Lock Screen and in the Dynamic Island. Shared by the app (which asks
/// iOS for the token the church's server uses to start it) and the BethelLive extension
/// (which draws it). The server sends the same names: `attributes-type` BethelLiveAttributes.
@available(iOS 16.1, *)
struct BethelLiveAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    /// e.g. "Sunday worship".
    var title: String
    /// e.g. "Now: Song 47 · యెహోవా నా కాపరి", or "".
    var detail: String
  }

  /// "Bethel Prayer House".
  var church: String
}
