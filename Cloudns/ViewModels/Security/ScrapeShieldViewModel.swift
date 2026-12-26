import Combine
import Foundation
import SwiftUI

/// Scrape Shield feature page: Email Address Obfuscation and Hotlink Protection.
@MainActor
final class ScrapeShieldViewModel: BaseLoadableViewModel {
    @Published private(set) var emailObfuscationEnabled = false
    @Published private(set) var hotlinkProtectionEnabled = false

    private let scrapeShieldService: ScrapeShieldServiceProtocol

    init(scrapeShieldService: ScrapeShieldServiceProtocol = ScrapeShieldService.shared) {
        self.scrapeShieldService = scrapeShieldService
        super.init()
    }

    func fetchSettings(zoneId: String) async {
        await executeLoadingTask {
            let settings = try await self.scrapeShieldService.getScrapeShieldSettings(zoneId: zoneId)
            self.emailObfuscationEnabled = settings.emailObfuscation == "on"
            self.hotlinkProtectionEnabled = settings.hotlinkProtection == "on"
        }
    }

    func updateEmailObfuscation(zoneId: String, isOn: Bool) async {
        let previous = emailObfuscationEnabled
        emailObfuscationEnabled = isOn
        if await !write(zoneId: zoneId, settingId: "email_obfuscation", isOn: isOn) {
            emailObfuscationEnabled = previous
        }
    }

    func updateHotlinkProtection(zoneId: String, isOn: Bool) async {
        let previous = hotlinkProtectionEnabled
        hotlinkProtectionEnabled = isOn
        if await !write(zoneId: zoneId, settingId: "hotlink_protection", isOn: isOn) {
            hotlinkProtectionEnabled = previous
        }
    }

    /// Writes one on/off setting; a failure is reported as an error toast and the caller
    /// restores the switch, so the page never shows a state Cloudflare did not accept.
    private func write(zoneId: String, settingId: String, isOn: Bool) async -> Bool {
        do {
            try await scrapeShieldService.updateScrapeShieldSetting(zoneId: zoneId, settingId: settingId, value: isOn ? "on" : "off")
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }
}
