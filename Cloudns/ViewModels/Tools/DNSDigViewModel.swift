import Combine
import Foundation

@MainActor
final class DNSDigViewModel: BaseLoadableViewModel {
    @Published var domainInput = ""
    @Published var selectedRecordType = "A"
    @Published var dnssecEnabled = false
    @Published var dnsResult: DNSLookupResult?
    @Published var benchmarkResult: DNSBenchmarkResult?
    @Published var showingRFCExport = false

    let recordTypes = ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "SOA", "SRV", "CAA", "HTTPS", "PTR", "DNSKEY", "DS"]

    private let service: DNSDigServiceProtocol
    /// Bumped per run; a slow earlier query must not overwrite a newer result,
    /// and a result must not reappear after the input it belongs to was edited.
    private var requestGeneration = 0

    init(service: DNSDigServiceProtocol = DNSDigService.shared) {
        self.service = service
        super.init()
    }

    func queryDNS() async {
        let domain = domainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        let type = selectedRecordType
        let dnssec = dnssecEnabled
        requestGeneration += 1
        let generation = requestGeneration
        dnsResult = nil
        await executeLoadingTask {
            let result = try await self.service.performDNSLookup(
                domain: domain,
                type: type,
                dnssec: dnssec
            )
            guard generation == self.requestGeneration,
                  self.domainInput.trimmingCharacters(in: .whitespacesAndNewlines) == domain,
                  self.selectedRecordType == type,
                  self.dnssecEnabled == dnssec else { return }
            self.dnsResult = result
        }
    }

    func runBenchmark() async {
        let domain = domainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        let type = selectedRecordType
        requestGeneration += 1
        let generation = requestGeneration
        benchmarkResult = nil
        await executeLoadingTask {
            let result = try await self.service.performDNSBenchmark(
                domain: domain,
                type: type
            )
            guard generation == self.requestGeneration,
                  self.domainInput.trimmingCharacters(in: .whitespacesAndNewlines) == domain,
                  self.selectedRecordType == type else { return }
            self.benchmarkResult = result
        }
    }
}
