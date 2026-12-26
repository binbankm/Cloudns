import Combine
import Foundation

@MainActor
final class IPLookupViewModel: BaseLoadableViewModel {
    private let service: IPLookupServiceProtocol

    @Published var ipInput = ""
    @Published var lookupResult: IPLookupResult?

    init(service: IPLookupServiceProtocol = IPLookupService.shared) {
        self.service = service
        super.init()
    }

    func queryIP() async {
        let target = ipInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        lookupResult = nil
        await executeLoadingTask {
            self.lookupResult = try await self.service.lookupIP(target: target)
        }
    }
}
