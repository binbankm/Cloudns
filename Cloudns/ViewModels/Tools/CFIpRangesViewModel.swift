import Combine
import Foundation

/// Loads Cloudflare's published IP ranges and checks addresses against them.
@MainActor
final class CFIpRangesViewModel: BaseLoadableViewModel {
    /// Result of checking one address.
    enum MatchResult: Equatable {
        case matched(cidr: String)
        case notCloudflare
        case invalidAddress
    }

    private let service: CFIpRangesServiceProtocol
    private var requestGeneration = 0

    @Published var ipv4List: [String] = []
    @Published var ipv6List: [String] = []
    @Published var testInput = "" {
        didSet {
            // A verdict belongs to the address it was computed for.
            if testInput != oldValue { matchResult = nil }
        }
    }

    @Published private(set) var matchResult: MatchResult?
    @Published var exportFormat = FirewallExportFormat.nginx

    init(service: CFIpRangesServiceProtocol = CFIpRangesService.shared) {
        self.service = service
        super.init()
    }

    /// The allowlist snippet in the selected format.
    var exportText: String {
        exportFormat.render(ipv4: ipv4List, ipv6: ipv6List)
    }

    func fetchIPRanges() async {
        requestGeneration += 1
        let generation = requestGeneration
        await executeLoadingTask {
            let ranges = try await self.service.getCloudflareIPs()
            guard generation == self.requestGeneration else { return }
            self.ipv4List = ranges.ipv4
            self.ipv6List = ranges.ipv6
            // A verdict computed against the previous list must not survive it.
            self.matchResult = nil
        }
    }

    /// Checks `testInput` against both range lists.
    func testAddress() {
        let address = testInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else {
            matchResult = nil
            return
        }
        guard CIDRMatcher.addressBytes(address) != nil else {
            matchResult = .invalidAddress
            return
        }
        if let cidr = CIDRMatcher.firstMatch(of: address, in: ipv4List + ipv6List) {
            matchResult = .matched(cidr: cidr)
        } else {
            matchResult = .notCloudflare
        }
    }
}
