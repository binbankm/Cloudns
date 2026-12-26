//
//  ToolPagesTests.swift
//  CloudnsTests
//
//  Batch 2c: tool page logic moved out of the views (CIDR matching, allowlist export).
//

@testable import Cloudns
import Foundation
import Testing

// MARK: - CIDR matching

@Suite("CIDR Matcher Tests")
struct CIDRMatcherTests {
    @Test("IPv4 addresses inside and outside a block")
    func testIPv4() {
        #expect(CIDRMatcher.contains("104.16.0.0/13", address: "104.21.45.12"))
        #expect(CIDRMatcher.contains("104.16.0.0/13", address: "104.23.255.255"))
        #expect(!CIDRMatcher.contains("104.16.0.0/13", address: "104.24.0.1"))
        #expect(CIDRMatcher.contains("0.0.0.0/0", address: "8.8.8.8"))
    }

    @Test("IPv6 addresses match by bits, not by text prefix")
    func testIPv6NotTextPrefix() {
        // The old view code only matched IPv6 when the address text started with the network text,
        // so 2400:cb00:2049::1 was reported as "not Cloudflare".
        #expect(CIDRMatcher.contains("2400:cb00::/32", address: "2400:cb00:2049::1"))
    }

    @Test("IPv6 blocks and mixed families")
    func testIPv6() {
        #expect(CIDRMatcher.contains("2606:4700::/32", address: "2606:4700:3033::ac43:a1b2"))
        #expect(!CIDRMatcher.contains("2606:4700::/32", address: "2606:4701::1"))
        #expect(!CIDRMatcher.contains("2606:4700::/32", address: "104.21.45.12"))
        #expect(!CIDRMatcher.contains("104.16.0.0/13", address: "2606:4700::1"))
    }

    @Test("Invalid input never matches")
    func testInvalid() {
        #expect(CIDRMatcher.addressBytes("not-an-ip") == nil)
        #expect(!CIDRMatcher.contains("104.16.0.0/33", address: "104.16.0.1"))
        #expect(!CIDRMatcher.contains("garbage/8", address: "104.16.0.1"))
        #expect(CIDRMatcher.firstMatch(of: "1.1.1.1", in: ["104.16.0.0/13", "1.1.1.0/24"]) == "1.1.1.0/24")
    }
}

// MARK: - Allowlist export

@Suite("Firewall Export Tests")
struct FirewallExportTests {
    private let ipv4 = ["173.245.48.0/20"]
    private let ipv6 = ["2400:cb00::/32"]

    @Test("Every format includes every range it supports")
    func testRanges() {
        for format in FirewallExportFormat.allCases {
            let text = format.render(ipv4: ipv4, ipv6: ipv6)
            #expect(text.contains("173.245.48.0/20"), "\(format.title)")
            #expect(text.contains("2400:cb00::/32"), "\(format.title)")
        }
    }

    @Test("iptables writes IPv6 ranges as ip6tables rules")
    func testIptablesFamilies() {
        let text = FirewallExportFormat.iptables.render(ipv4: ipv4, ipv6: ipv6)
        #expect(text.contains("iptables -A INPUT -p tcp -m multiport --dports 80,443 -s 173.245.48.0/20 -j ACCEPT"))
        #expect(text.contains("ip6tables -A INPUT -p tcp -m multiport --dports 80,443 -s 2400:cb00::/32 -j ACCEPT"))
    }

    @Test("JSON export is valid and keyed by family")
    func testJSON() throws {
        let text = FirewallExportFormat.json.render(ipv4: ipv4, ipv6: ipv6)
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String]]
        #expect(object?["ipv4_cidrs"] == ipv4)
        #expect(object?["ipv6_cidrs"] == ipv6)
    }
}
