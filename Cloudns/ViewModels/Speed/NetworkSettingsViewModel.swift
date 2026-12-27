import Combine
import Foundation
import SwiftUI

@MainActor
final class NetworkSettingsViewModel: BaseLoadableViewModel {
    @Published var ipv6: Bool = false
    @Published var websockets: Bool = false
    @Published var http2: Bool = false
    @Published var http3: Bool = false
    @Published var ipGeolocation: Bool = false
    @Published var originMaxHttpVersion: String = "2"
    @Published var h2Prioritization: String = "off"
    @Published var originErrorPagePassThru: Bool = false

    private let networkService: NetworkSettingsServiceProtocol

    init(networkService: NetworkSettingsServiceProtocol = NetworkSettingsService.shared) {
        self.networkService = networkService
        super.init()
    }

    func fetchSettings(zoneId: String) async {
        isLoading = true
        errorMessage = nil

        do {
            let res = try await networkService.getNetworkSettings(zoneId: zoneId)
            self.ipv6 = res.ipv6
            self.websockets = res.websockets
            self.http2 = res.http2
            self.http3 = res.http3
            self.ipGeolocation = res.ipGeolocation
            self.originMaxHttpVersion = res.originMaxHttpVersion
            self.h2Prioritization = res.h2Prioritization
            self.originErrorPagePassThru = res.originErrorPagePassThru
            self.hasFetchedData = true
        } catch {
            self.errorMessage = String(localized: "Failed to load network settings: \(error.localizedDescription)")
        }

        isLoading = false
    }

    func updateIPv6(zoneId: String, isOn: Bool) async {
        let previous = self.ipv6
        self.ipv6 = isOn
        HapticManager.impact(.medium)
        do {
            self.ipv6 = try await networkService.updateIPv6(zoneId: zoneId, isOn: isOn)
        } catch {
            self.ipv6 = previous
            self.errorMessage = error.localizedDescription
        }
    }

    func updateWebsockets(zoneId: String, isOn: Bool) async {
        let previous = self.websockets
        self.websockets = isOn
        HapticManager.impact(.medium)
        do {
            self.websockets = try await networkService.updateWebsockets(zoneId: zoneId, isOn: isOn)
        } catch {
            self.websockets = previous
            self.errorMessage = error.localizedDescription
        }
    }

    func updateHTTP2(zoneId: String, isOn: Bool) async {
        let previous = self.http2
        self.http2 = isOn
        HapticManager.impact(.medium)
        do {
            self.http2 = try await networkService.updateHTTP2(zoneId: zoneId, isOn: isOn)
        } catch {
            self.http2 = previous
            self.errorMessage = error.localizedDescription
        }
    }

    func updateHTTP3(zoneId: String, isOn: Bool) async {
        let previous = self.http3
        self.http3 = isOn
        HapticManager.impact(.medium)
        do {
            self.http3 = try await networkService.updateHTTP3(zoneId: zoneId, isOn: isOn)
        } catch {
            self.http3 = previous
            self.errorMessage = error.localizedDescription
        }
    }

    func updateIPGeolocation(zoneId: String, isOn: Bool) async {
        let previous = self.ipGeolocation
        self.ipGeolocation = isOn
        HapticManager.impact(.medium)
        do {
            self.ipGeolocation = try await networkService.updateIPGeolocation(zoneId: zoneId, isOn: isOn)
        } catch {
            self.ipGeolocation = previous
            self.errorMessage = error.localizedDescription
        }
    }

    func updateOriginMaxHTTPVersion(zoneId: String, version: String) async {
        let previous = self.originMaxHttpVersion
        self.originMaxHttpVersion = version
        HapticManager.impact(.medium)
        do {
            self.originMaxHttpVersion = try await networkService.updateOriginMaxHTTPVersion(zoneId: zoneId, version: version)
        } catch {
            self.originMaxHttpVersion = previous
            self.errorMessage = error.localizedDescription
        }
    }

    func updateH2Prioritization(zoneId: String, value: String) async {
        let previous = self.h2Prioritization
        self.h2Prioritization = value
        HapticManager.impact(.medium)
        do {
            self.h2Prioritization = try await networkService.updateH2Prioritization(zoneId: zoneId, value: value)
        } catch {
            self.h2Prioritization = previous
            self.errorMessage = error.localizedDescription
        }
    }

    func updateOriginErrorPagePassThru(zoneId: String, isOn: Bool) async {
        let previous = self.originErrorPagePassThru
        self.originErrorPagePassThru = isOn
        HapticManager.impact(.medium)
        do {
            self.originErrorPagePassThru = try await networkService.updateOriginErrorPagePassThru(zoneId: zoneId, isOn: isOn)
        } catch {
            self.originErrorPagePassThru = previous
            self.errorMessage = error.localizedDescription
        }
    }
}
