import Combine
import Foundation

@MainActor
final class WhoisViewModel: BaseLoadableViewModel {
    @Published var domainInput = ""
    @Published var info: WhoisInfo?

    private let service: WhoisServiceProtocol

    init(service: WhoisServiceProtocol = WhoisService.shared) {
        self.service = service
        super.init()
    }

    func performLookup() async {
        let domain = domainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        info = nil
        await executeLoadingTask {
            self.info = try await self.service.lookup(domain: domain)
        }
    }
}
