import Combine
import Foundation
import SwiftUI

@MainActor
class EdgeCertificatesViewModel: BaseLoadableViewModel {
    @Published var certificates: [EdgeCertificateModel] = []
    @Published var isUniversalSSLEnabled: Bool = true

    private let certService: CertificateServiceProtocol

    init(certService: CertificateServiceProtocol = CertificateService.shared) {
        self.certService = certService
        super.init()
    }

    private var fetchGeneration = 0

    func fetchCertificates(zoneId: String) async {
        fetchGeneration += 1
        let generation = fetchGeneration
        isLoading = true
        errorMessage = nil

        do {
            async let fetchPacks = certService.getCertificates(zoneId: zoneId)
            async let fetchUni = Result.catching { try await certService.getUniversalSSLSetting(zoneId: zoneId) }
            async let fetchCustom = Result.catching { try await certService.fetchCustomCertificates(zoneId: zoneId) }
            let packs = try await fetchPacks
            let uniResult = await fetchUni
            let customResult = await fetchCustom
            guard generation == fetchGeneration else { return }
            if let uniEnabled = uniResult.value {
                self.isUniversalSSLEnabled = uniEnabled
            }
            let customCerts = customResult.value ?? []
            // Partial failures are surfaced, not shown as "enabled" / "none".
            if let failure = uniResult.failure ?? customResult.failure {
                self.errorMessage = APIError.formatCloudflareError(failure.localizedDescription)
            }

            var unifiedCerts: [EdgeCertificateModel] = []

            // Map certificate packs (Universal & Advanced)
            for pack in packs {
                if let certs = pack.certificates, let first = certs.first {
                    unifiedCerts.append(EdgeCertificateModel(
                        id: pack.id,
                        type: pack.type,
                        hosts: first.hosts,
                        issuer: first.issuer,
                        status: pack.status,
                        expiresOn: first.expires_on,
                        signature: first.signature
                    ))
                } else {
                    unifiedCerts.append(EdgeCertificateModel(
                        id: pack.id,
                        type: pack.type,
                        hosts: pack.hosts,
                        issuer: "Cloudflare",
                        status: pack.status,
                        expiresOn: "N/A",
                        signature: "N/A"
                    ))
                }
            }

            // Map Custom Certificates
            for cert in customCerts {
                unifiedCerts.append(EdgeCertificateModel(
                    id: cert.id,
                    type: "custom",
                    hosts: cert.hosts,
                    issuer: cert.issuer ?? String(localized: "Custom CA"),
                    status: cert.status ?? "active",
                    expiresOn: cert.expiresOn ?? "N/A",
                    signature: cert.signature ?? String(localized: "Custom")
                ))
            }

            self.certificates = unifiedCerts.sorted(by: { $0.type > $1.type })
            self.hasFetchedData = true
        } catch is CancellationError {
            // Superseded by a newer fetch.
        } catch {
            if generation == fetchGeneration {
                self.errorMessage = error.localizedDescription
                self.hasFetchedData = true
            }
        }

        if generation == fetchGeneration {
            isLoading = false
        }
    }

    func toggleUniversalSSL(zoneId: String, enabled: Bool) async {
        isUniversalSSLEnabled = enabled
        do {
            try await certService.updateUniversalSSL(zoneId: zoneId, enabled: enabled)
            await fetchCertificates(zoneId: zoneId)
        } catch {
            isUniversalSSLEnabled = !enabled
            reportActionError(error)
        }
    }

    func deleteCertificate(zoneId: String, cert: EdgeCertificateModel) async {
        do {
            if cert.type.lowercased() == "custom" {
                try await certService.deleteCustomCertificate(zoneId: zoneId, certificateId: cert.id)
            } else {
                try await certService.deleteCertificatePack(zoneId: zoneId, packId: cert.id)
            }
            await fetchCertificates(zoneId: zoneId)
        } catch {
            reportActionError(error)
        }
    }

    /// Returns nil on success, otherwise the formatted Cloudflare error.
    func uploadCustomCertificate(zoneId: String, draft: CustomCertificateUploadDraft) async -> String? {
        do {
            try await certService.uploadCustomCertificate(zoneId: zoneId, draft: draft)
            await fetchCertificates(zoneId: zoneId)
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }
}
