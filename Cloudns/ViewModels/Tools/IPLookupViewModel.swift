import Combine
import Foundation

@MainActor
final class IPLookupViewModel: BaseLoadableViewModel {
    private let service: IPLookupServiceProtocol
    private var requestGeneration = 0

    @Published var ipInput = ""
    @Published var lookupResult: IPLookupResult?

    init(service: IPLookupServiceProtocol = IPLookupService.shared) {
        self.service = service
        super.init()
    }

    func queryIP() async {
        let target = ipInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        requestGeneration += 1
        let generation = requestGeneration
        lookupResult = nil
        await executeLoadingTask {
            let result = try await self.service.lookupIP(target: target)
            guard generation == self.requestGeneration,
                  self.ipInput.trimmingCharacters(in: .whitespacesAndNewlines) == target else { return }
            self.lookupResult = result
        }
    }
}
