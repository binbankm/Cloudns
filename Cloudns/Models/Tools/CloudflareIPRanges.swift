import Foundation

// MARK: - CIDR matching

/// Checks whether an IPv4 or IPv6 address falls inside a CIDR block (`104.16.0.0/13`, `2400:cb00::/32`).
enum CIDRMatcher {
    /// Parses an address into its raw bytes (4 for IPv4, 16 for IPv6), or `nil` when it is not an IP.
    static func addressBytes(_ text: String) -> [UInt8]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var v4 = in_addr()
        if inet_pton(AF_INET, trimmed, &v4) == 1 {
            return withUnsafeBytes(of: &v4) { Array($0) }
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, trimmed, &v6) == 1 {
            return withUnsafeBytes(of: &v6) { Array($0) }
        }
        return nil
    }

    /// `true` when `address` is inside `cidr`. Mixed families (IPv4 address, IPv6 block) never match.
    static func contains(_ cidr: String, address: String) -> Bool {
        let parts = cidr.split(separator: "/", maxSplits: 1).map(String.init)
        guard let network = parts.first.flatMap(addressBytes),
              let host = addressBytes(address),
              network.count == host.count else { return false }
        let maxPrefix = network.count * 8
        let prefix = parts.count == 2 ? (Int(parts[1]) ?? -1) : maxPrefix
        guard (0 ... maxPrefix).contains(prefix) else { return false }

        let fullBytes = prefix / 8
        if network.prefix(fullBytes) != host.prefix(fullBytes) { return false }
        let remainingBits = prefix % 8
        guard remainingBits > 0 else { return true }
        let mask = UInt8(truncatingIfNeeded: 0xFF << (8 - remainingBits))
        return network[fullBytes] & mask == host[fullBytes] & mask
    }

    /// The first block in `ranges` that contains `address`.
    static func firstMatch(of address: String, in ranges: [String]) -> String? {
        ranges.first { contains($0, address: address) }
    }
}

// MARK: - Allowlist export

/// Server configuration snippets that trust or allow Cloudflare's published IP ranges.
enum FirewallExportFormat: String, CaseIterable, Identifiable {
    case nginx = "Nginx"
    case apache = "Apache"
    case ufw = "UFW"
    case caddy = "Caddy"
    case iptables
    case json = "JSON"

    var id: String { rawValue }

    /// Display name; product names are not translated.
    var title: String { rawValue }

    /// The snippet for the given IPv4 and IPv6 ranges.
    func render(ipv4: [String], ipv6: [String]) -> String {
        let all = ipv4 + ipv6
        switch self {
        case .nginx:
            return (["# Cloudflare Real IP Configuration for Nginx"]
                + all.map { "set_real_ip_from \($0);" }
                + ["real_ip_header CF-Connecting-IP;"]).joined(separator: "\n")
        case .apache:
            return (["# Cloudflare RemoteIP Configuration for Apache (.htaccess / httpd.conf)", "RemoteIPHeader CF-Connecting-IP"]
                + all.map { "RemoteIPTrustedProxy \($0)" }).joined(separator: "\n")
        case .ufw:
            return (["# Cloudflare UFW Allow Rules"]
                + all.map { "sudo ufw allow proto tcp from \($0) to any port 80,443" }).joined(separator: "\n")
        case .caddy:
            return (["# Cloudflare Trusted Proxies for Caddyfile", "trusted_proxies static \\"]
                + all.map { "    \($0) \\" }).joined(separator: "\n")
        case .iptables:
            // iptables is IPv4 only; IPv6 needs ip6tables with the same rule.
            return (["# Cloudflare iptables Rules"]
                + ipv4.map { "iptables -A INPUT -p tcp -m multiport --dports 80,443 -s \($0) -j ACCEPT" }
                + ipv6.map { "ip6tables -A INPUT -p tcp -m multiport --dports 80,443 -s \($0) -j ACCEPT" }).joined(separator: "\n")
        case .json:
            let payload = ["ipv4_cidrs": ipv4, "ipv6_cidrs": ipv6]
            guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
                  let text = String(data: data, encoding: .utf8) else { return "{}" }
            return text
        }
    }
}
