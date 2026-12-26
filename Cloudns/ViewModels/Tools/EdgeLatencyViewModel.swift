import Combine
import Foundation

@MainActor
final class EdgeLatencyViewModel: BaseLoadableViewModel {
    @Published var latencyHostInput = ""
    @Published var latencyRounds = 6
    @Published var latencyResult: EdgeLatencyResult?

    private let service: EdgeLatencyServiceProtocol

    init(service: EdgeLatencyServiceProtocol = EdgeLatencyService.shared) {
        self.service = service
        super.init()
    }

    func testLatency() async {
        let host = latencyHostInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        latencyResult = nil
        await executeLoadingTask {
            self.latencyResult = try await self.service.performEdgeLatencyTest(host: host, rounds: self.latencyRounds)
        }
    }
}
