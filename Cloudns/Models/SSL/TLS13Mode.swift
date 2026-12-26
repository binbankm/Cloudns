import Foundation

/// Value of the `tls_1_3` zone setting. Cloudflare reports `zrt` for "on, with 0-RTT", so a plain Bool
/// would show it as off and a toggle would overwrite it with `on`, silently dropping 0-RTT.
enum TLS13Mode: String, Equatable, Sendable {
    case off
    case on
    case zeroRTT = "zrt"

    init(apiValue: String?) {
        switch apiValue?.lowercased() {
        case "zrt": self = .zeroRTT
        case "on", "true": self = .on
        default: self = .off
        }
    }

    var isEnabled: Bool { self != .off }

    /// The value to send when the user switches TLS 1.3 on or off, keeping 0-RTT when it was set.
    static func target(enabling: Bool, previous: TLS13Mode, keepZeroRTT: Bool) -> TLS13Mode {
        guard enabling else { return .off }
        return previous == .zeroRTT || keepZeroRTT ? .zeroRTT : .on
    }
}
