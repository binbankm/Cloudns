import Combine
import Foundation

@MainActor
final class CertInspectViewModel: BaseLoadableViewModel {
    private let service: CertInspectServiceProtocol

    @Published var domainInput = ""
    @Published var certDetails: SSLCertDetails?

    init(service: CertInspectServiceProtocol = CertInspectService.shared) {
        self.service = service
        super.init()
    }

    func inspectCert() async {
        let domain = domainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        certDetails = nil
        await executeLoadingTask {
            self.certDetails = try await self.service.inspectSSLCertificate(domain: domain)
        }
    }
}
