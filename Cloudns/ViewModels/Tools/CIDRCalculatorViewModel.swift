import Combine
import Foundation

@MainActor
final class CIDRCalculatorViewModel: BaseLoadableViewModel {
    @Published var cidrInput = "192.168.1.0/24"
    @Published private(set) var subnetResult: SubnetCalculationResult?
    @Published private(set) var subnetError: String?

    private let service: CIDRCalculatorServiceProtocol

    init(service: CIDRCalculatorServiceProtocol = CIDRCalculatorService.shared) {
        self.service = service
        super.init()
        calculateSubnet()
    }

    func calculateSubnet() {
        let clean = cidrInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            subnetResult = nil
            subnetError = nil
            return
        }
        if let result = service.calculateSubnet(cidr: clean) {
            subnetResult = result
            subnetError = nil
        } else {
            subnetResult = nil
            subnetError = String(localized: "Invalid CIDR notation (e.g. 192.168.1.0/24)")
        }
    }
}
