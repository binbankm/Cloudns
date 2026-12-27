import Combine
import Foundation

@MainActor
final class WhoisViewModel: BaseLoadableViewModel {
    @Published var domainInput = ""
    @Published var info: WhoisInfo?

    private let service: WhoisServiceProtocol
    private var requestGeneration = 0

    init(service: WhoisServiceProtocol = WhoisService.shared) {
        self.service = service
        super.init()
    }

    func performLookup() async {
        let domain = domainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        requestGeneration += 1
        let generation = requestGeneration
        info = nil
        await executeLoadingTask {
            let result = try await self.service.lookup(domain: domain)
            guard generation == self.requestGeneration,
                  self.domainInput.trimmingCharacters(in: .whitespacesAndNewlines) == domain else { return }
            self.info = result
        }
    }
}
