import Foundation

/// Subnet calculator for IPv4 and IPv6 CIDR blocks, computed on the raw address bytes.
protocol CIDRCalculatorServiceProtocol: Sendable {
    func calculateSubnet(cidr: String) -> SubnetCalculationResult?
}

final class CIDRCalculatorService: CIDRCalculatorServiceProtocol {
    static let shared = CIDRCalculatorService()

    private init() {}

    func calculateSubnet(cidr: String) -> SubnetCalculationResult? {
        let clean = cidr.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = clean.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              !parts[1].isEmpty,
              parts[1].allSatisfy(\.isNumber),
              let prefix = Int(parts[1]),
              let address = CIDRMatcher.addressBytes(String(parts[0])) else {
            return nil
        }
        let bitCount = address.count * 8
        guard (0 ... bitCount).contains(prefix) else { return nil }
        let isIPv6 = address.count == 16

        let mask = Self.maskBytes(bitCount: bitCount, prefix: prefix)
        let wildcard = mask.map { ~$0 }
        let network = zip(address, mask).map { $0.0 & $0.1 }
        let last = zip(network, wildcard).map { $0.0 | $0.1 }

        let usableRange: String
        let usableHosts: String
        if isIPv6 {
            // IPv6 has no network/broadcast reservation: every address in the block is usable.
            usableRange = prefix == bitCount
                ? Self.format(network)
                : "\(Self.format(network)) - \(Self.format(last))"
            usableHosts = Self.powerOfTwo(bitCount - prefix)
        } else if prefix <= 30 {
            usableRange = "\(Self.format(Self.adding(1, to: network))) - \(Self.format(Self.adding(-1, to: last)))"
            usableHosts = String((UInt64(1) << UInt64(bitCount - prefix)) - 2)
        } else if prefix == 31 {
            // RFC 3021 point-to-point link: both addresses are usable.
            usableRange = "\(Self.format(network)) - \(Self.format(last))"
            usableHosts = "2"
        } else {
            usableRange = Self.format(network)
            usableHosts = "1"
        }

        return SubnetCalculationResult(
            cidrInput: clean,
            isIPv6: isIPv6,
            prefixLength: prefix,
            networkAddress: Self.format(network),
            lastAddress: Self.format(last),
            netmask: Self.format(mask),
            wildcardMask: Self.format(wildcard),
            usableHostRange: usableRange,
            totalUsableHosts: usableHosts,
            binaryMask: Self.binaryMask(mask),
            ipClass: isIPv6 ? Self.ipv6Type(network) : Self.ipv4Class(network)
        )
    }

    // MARK: - Byte arithmetic

    private static func maskBytes(bitCount: Int, prefix: Int) -> [UInt8] {
        (0 ..< bitCount / 8).map { byteIndex in
            let bitsInByte = min(8, max(0, prefix - byteIndex * 8))
            return bitsInByte == 0 ? 0 : UInt8(truncatingIfNeeded: 0xFF << (8 - bitsInByte))
        }
    }

    /// Adds a small signed value to a big-endian address, saturating at the ends.
    private static func adding(_ delta: Int, to bytes: [UInt8]) -> [UInt8] {
        var result = bytes
        var carry = delta
        var index = result.count - 1
        while carry != 0, index >= 0 {
            let sum = Int(result[index]) + carry
            result[index] = UInt8(truncatingIfNeeded: sum)
            carry = sum > 255 ? 1 : (sum < 0 ? -1 : 0)
            index -= 1
        }
        return result
    }

    /// `2^exponent` as a decimal string, for IPv6 host counts beyond 64 bits.
    private static func powerOfTwo(_ exponent: Int) -> String {
        var digits: [UInt8] = [1]
        for _ in 0 ..< exponent {
            var carry = 0
            for index in digits.indices {
                let doubled = Int(digits[index]) * 2 + carry
                digits[index] = UInt8(doubled % 10)
                carry = doubled / 10
            }
            if carry > 0 {
                digits.append(UInt8(carry))
            }
        }
        return digits.reversed().map(String.init).joined()
    }

    // MARK: - Formatting

    private static func format(_ bytes: [UInt8]) -> String {
        if bytes.count == 4 {
            return bytes.map(String.init).joined(separator: ".")
        }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        var address = in6_addr()
        withUnsafeMutableBytes(of: &address) { raw in
            raw.copyBytes(from: bytes)
        }
        guard inet_ntop(AF_INET6, &address, &buffer, socklen_t(buffer.count)) != nil else {
            return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
        }
        return String(cString: buffer)
    }

    private static func binaryMask(_ mask: [UInt8]) -> String {
        mask.map { byte in
            let bits = String(byte, radix: 2)
            return String(repeating: "0", count: 8 - bits.count) + bits
        }.joined(separator: ".")
    }

    private static func ipv4Class(_ network: [UInt8]) -> String {
        switch network[0] {
        case 0 ..< 128: return "Class A"
        case 128 ..< 192: return "Class B"
        case 192 ..< 224: return "Class C"
        case 224 ..< 240: return "Class D (Multicast)"
        default: return "Class E (Experimental)"
        }
    }

    private static func ipv6Type(_ network: [UInt8]) -> String {
        if network.allSatisfy({ $0 == 0 }) { return "Unspecified" }
        if network.dropLast().allSatisfy({ $0 == 0 }), network.last == 1 { return "Loopback" }
        if network[0] == 0xFF { return "Multicast" }
        if network[0] == 0xFE, network[1] & 0xC0 == 0x80 { return "Link-Local" }
        if network[0] & 0xFE == 0xFC { return "Unique Local" }
        if network[0] & 0xE0 == 0x20 { return "Global Unicast" }
        return "Reserved"
    }
}
