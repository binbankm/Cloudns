import Combine
import Foundation

@MainActor
final class HTTPHeaderInspectorViewModel: BaseLoadableViewModel {
    @Published var httpUrlInput = ""
    @Published var httpMethod = "HEAD"
    @Published var httpResult: HTTPInspectionResult?

    let httpMethods = ["HEAD", "GET", "OPTIONS"]

    private let service: HTTPHeaderInspectorServiceProtocol
    private var requestGeneration = 0

    init(service: HTTPHeaderInspectorServiceProtocol = HTTPHeaderInspectorService.shared) {
        self.service = service
        super.init()
    }

    func inspectHTTP() async {
        let url = httpUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        let method = httpMethod
        requestGeneration += 1
        let generation = requestGeneration
        httpResult = nil
        await executeLoadingTask {
            let result = try await self.service.inspectHTTPHeaders(urlString: url, method: method)
            guard generation == self.requestGeneration,
                  self.httpUrlInput.trimmingCharacters(in: .whitespacesAndNewlines) == url,
                  self.httpMethod == method else { return }
            self.httpResult = result
        }
    }
}
