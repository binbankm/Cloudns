import Combine
import Foundation

@MainActor
final class DNSPropagationViewModel: BaseLoadableViewModel {
    @Published var propagationDomain = ""
    @Published var propagationType = "A"
    @Published var expectedValue = ""
    @Published var propagationResult: DNSPropagationResult?

    let recordTypes = ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "SOA"]

    private let service: DNSPropagationServiceProtocol

    init(service: DNSPropagationServiceProtocol = DNSPropagationService.shared) {
        self.service = service
        super.init()
    }

    func queryPropagation() async {
        let domain = propagationDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        propagationResult = nil
        let expected = expectedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        await executeLoadingTask {
            self.propagationResult = try await self.service.performDNSPropagation(
                domain: domain,
                type: self.propagationType,
                expectedValue: expected.isEmpty ? nil : expected
            )
        }
    }
}
