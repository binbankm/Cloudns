import Combine
import Foundation
import SwiftUI

@MainActor
final class LoginViewModel: BaseLoadableViewModel {
    @Published var email: String = ""
    @Published var apiKey: String = ""

    private let authService: AuthServiceProtocol

    public init(authService: AuthServiceProtocol = AuthService.shared) {
        self.authService = authService
        super.init()
    }

    func login(onSuccess: (() -> Void)? = nil) async {
        // The keyboard's Go key can re-submit while a login is already running.
        guard !isLoading else { return }
        errorMessage = nil

        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedEmail.isEmpty || trimmedKey.isEmpty {
            errorMessage = String(localized: "Please enter both Email and Global API Key.")
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            _ = try await authService.verifyCredentials(email: trimmedEmail, apiKey: trimmedKey)
            guard AccountManager.shared.addAccount(email: trimmedEmail, apiKey: trimmedKey) else {
                errorMessage = String(localized: "Could not save the credential to the Keychain. Unlock the device and try again.")
                return
            }
            // Do not keep the Global API Key in the published field after sign-in.
            apiKey = ""
            hasFetchedData = true
            onSuccess?()
        } catch {
            self.errorMessage = APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    /// Fills the key from the clipboard, trimmed. Returns false when the clipboard holds no text.
    @discardableResult
    func pasteAPIKey(from pasteboard: UIPasteboard = .general) -> Bool {
        guard let clip = pasteboard.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty else {
            return false
        }
        apiKey = clip
        return true
    }

    /// True when both fields have text, so the login button can be enabled.
    var canSubmit: Bool {
        !isLoading && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
