import Combine
import Foundation

@MainActor
final class EdgeLatencyViewModel: BaseLoadableViewModel {
    @Published var latencyHostInput = ""
    @Published var latencyRounds = 6
    @Published var latencyResult: EdgeLatencyResult?

    private let service: EdgeLatencyServiceProtocol
    private var requestGeneration = 0

    init(service: EdgeLatencyServiceProtocol = EdgeLatencyService.shared) {
        self.service = service
        super.init()
    }

    func testLatency() async {
        let host = latencyHostInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        let rounds = latencyRounds
        requestGeneration += 1
        let generation = requestGeneration
        latencyResult = nil
        await executeLoadingTask {
            let result = try await self.service.performEdgeLatencyTest(host: host, rounds: rounds)
            guard generation == self.requestGeneration,
                  self.latencyHostInput.trimmingCharacters(in: .whitespacesAndNewlines) == host,
                  self.latencyRounds == rounds else { return }
            self.latencyResult = result
        }
    }
}
