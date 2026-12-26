import Combine
import Foundation

@MainActor
final class CFTraceViewModel: BaseLoadableViewModel {
    private let service: CFTraceServiceProtocol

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
        await executeLoadingTask {
            self.traceFields = try await self.service.getCFTrace(host: self.host)
        }
    }
}
