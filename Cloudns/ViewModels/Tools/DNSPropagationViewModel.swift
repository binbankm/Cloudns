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
    private var requestGeneration = 0

    init(service: DNSPropagationServiceProtocol = DNSPropagationService.shared) {
        self.service = service
        super.init()
    }

    func queryPropagation() async {
        let domain = propagationDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        let type = propagationType
        let expected = expectedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        requestGeneration += 1
        let generation = requestGeneration
        propagationResult = nil
        await executeLoadingTask {
            let result = try await self.service.performDNSPropagation(
                domain: domain,
                type: type,
                expectedValue: expected.isEmpty ? nil : expected
            )
            guard generation == self.requestGeneration,
                  self.propagationDomain.trimmingCharacters(in: .whitespacesAndNewlines) == domain,
                  self.propagationType == type,
                  self.expectedValue.trimmingCharacters(in: .whitespacesAndNewlines) == expected else { return }
            self.propagationResult = result
        }
    }
}
