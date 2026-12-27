import Combine
import Foundation

@MainActor
final class CertInspectViewModel: BaseLoadableViewModel {
    private let service: CertInspectServiceProtocol
    private var requestGeneration = 0

    @Published var domainInput = ""
    @Published var certDetails: SSLCertDetails?

    init(service: CertInspectServiceProtocol = CertInspectService.shared) {
        self.service = service
        super.init()
    }

    func inspectCert() async {
        let domain = domainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        requestGeneration += 1
        let generation = requestGeneration
        certDetails = nil
        await executeLoadingTask {
            let details = try await self.service.inspectSSLCertificate(domain: domain)
            guard generation == self.requestGeneration,
                  self.domainInput.trimmingCharacters(in: .whitespacesAndNewlines) == domain else { return }
            self.certDetails = details
        }
    }
}
