import Combine
import Foundation

@MainActor
final class HTTPHeaderInspectorViewModel: BaseLoadableViewModel {
    @Published var httpUrlInput = ""
    @Published var httpMethod = "HEAD"
    @Published var httpResult: HTTPInspectionResult?

    let httpMethods = ["HEAD", "GET", "OPTIONS"]

    private let service: HTTPHeaderInspectorServiceProtocol

    init(service: HTTPHeaderInspectorServiceProtocol = HTTPHeaderInspectorService.shared) {
        self.service = service
        super.init()
    }

    func inspectHTTP() async {
        let url = httpUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        httpResult = nil
        await executeLoadingTask {
            self.httpResult = try await self.service.inspectHTTPHeaders(urlString: url, method: self.httpMethod)
        }
    }
}
