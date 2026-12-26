import Foundation

// MARK: - Subnet & CIDR Calculation Models

public struct SubnetCalculationResult: Equatable, Sendable {
    public let cidrInput: String
    public let isIPv6: Bool
    public let prefixLength: Int
    public let networkAddress: String
    /// Broadcast address (IPv4) or last address in the block (IPv6 has no broadcast).
    public let lastAddress: String
    public let netmask: String
    public let wildcardMask: String
    public let usableHostRange: String
    /// Usable host count as a decimal string (IPv6 blocks exceed 64 bits).
    public let totalUsableHosts: String
    public let binaryMask: String
    /// Address class (IPv4) or address type (IPv6: global unicast, link-local, …).
    public let ipClass: String

    public init(
        cidrInput: String,
        isIPv6: Bool,
        prefixLength: Int,
        networkAddress: String,
        lastAddress: String,
        netmask: String,
        wildcardMask: String,
        usableHostRange: String,
        totalUsableHosts: String,
        binaryMask: String,
        ipClass: String
    ) {
        self.cidrInput = cidrInput
        self.isIPv6 = isIPv6
        self.prefixLength = prefixLength
        self.networkAddress = networkAddress
        self.lastAddress = lastAddress
        self.netmask = netmask
        self.wildcardMask = wildcardMask
        self.usableHostRange = usableHostRange
        self.totalUsableHosts = totalUsableHosts
        self.binaryMask = binaryMask
        self.ipClass = ipClass
    }
}
