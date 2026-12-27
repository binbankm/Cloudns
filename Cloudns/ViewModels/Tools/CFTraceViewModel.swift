import Combine
import Foundation

@MainActor
final class CFTraceViewModel: BaseLoadableViewModel {
    private let service: CFTraceServiceProtocol
    private var requestGeneration = 0

    @Published var host = "www.cloudflare.com"
    @Published var traceFields: [HTTPHeaderItem] = []

    init(service: CFTraceServiceProtocol = CFTraceService.shared) {
        self.service = service
        super.init()
    }

    /// The host as probed (scheme/path stripped), for display and the copied cURL command.
    var normalizedHost: String {
        DiagnosticInput.host(from: host)
    }

    var coloCode: String? { value(for: "colo") }
    var clientIp: String? { value(for: "ip") }
    var locCountry: String? { value(for: "loc") }
    var warpStatus: String? { value(for: "warp") }

    private func value(for key: String) -> String? {
        traceFields.first { $0.key == key }?.value
    }

    func queryTrace() async {
        let queriedHost = host
        requestGeneration += 1
        let generation = requestGeneration
        await executeLoadingTask {
            let fields = try await self.service.getCFTrace(host: queriedHost)
            guard generation == self.requestGeneration, self.host == queriedHost else { return }
            self.traceFields = fields
        }
    }
}
