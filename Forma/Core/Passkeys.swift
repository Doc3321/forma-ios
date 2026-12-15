import AuthenticationServices
import Foundation
import UIKit

/// Native passkeys (Face ID / Touch ID) against the same WebAuthn endpoints the web app uses (/api/auth/passkeys):
/// the server hands out the standard JSON options and keeps the challenge in a short-lived cookie (HTTPCookieStorage),
/// iOS signs it, and the result goes back as the standard JSON credential with base64url fields.
/// The relying party is the server's own domain (its `rpId`, else the FORMA host); the app's Associated Domains
/// entitlement (`webcredentials:<FORMA host>`) plus the site's apple-app-site-association file link the two.
enum Passkeys {
    /// Signs in with a passkey saved for the FORMA domain (no email needed). `autoFill` shows the passkey in the
    /// keyboard's QuickType bar of the email field instead of a sheet. Throws `CancellationError` when the person
    /// dismisses the sheet or the request is cancelled.
    @MainActor
    static func signIn(autoFill: Bool = false) async throws {
        let options: RequestOptions
        if autoFill {
            guard !modalInFlight else { throw CancellationError() }
            let fetch = Task { try await API.shared.post("/api/auth/passkeys/request-options", as: RequestOptions.self) }
            autoFillFetch = fetch
            defer { if autoFillFetch == fetch { autoFillFetch = nil } }
            options = try await fetch.value
            // A sheet request started meanwhile owns the server's challenge now.
            guard !modalInFlight, !Task.isCancelled else { throw CancellationError() }
        } else {
            modalInFlight = true
            defer { modalInFlight = false }
            PasskeyRun.cancelAutoFill()
            // The challenge lives in one cookie: let a pending AutoFill fetch land first so it can't overwrite ours.
            _ = try? await autoFillFetch?.value
            options = try await API.shared.post("/api/auth/passkeys/request-options", as: RequestOptions.self)
            try await authenticate(options: options, autoFill: false)
            return
        }
        try await authenticate(options: options, autoFill: true)
    }

    @MainActor private static var modalInFlight = false
    @MainActor private static var autoFillFetch: Task<RequestOptions, Error>?

    @MainActor
    private static func authenticate(options: RequestOptions, autoFill: Bool) async throws {
        guard let challenge = Data(base64URL: options.challenge) else { throw PasskeyError.badOptions }
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: try relyingParty(options.rpId))
        let request = provider.createCredentialAssertionRequest(challenge: challenge)
        request.allowedCredentials = (options.allowCredentials ?? []).compactMap { d in
            Data(base64URL: d.id).map { ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0) }
        }
        if let uv = options.userVerification { request.userVerificationPreference = .init(rawValue: uv) }

        let authorization = try await PasskeyRun(request).perform(autoFill: autoFill)
        guard let a = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialAssertion else { throw PasskeyError.unexpected }
        let credential = CredentialJSON(
            id: a.credentialID.base64URL, rawId: a.credentialID.base64URL,
            response: .init(clientDataJSON: a.rawClientDataJSON.base64URL, authenticatorData: a.rawAuthenticatorData.base64URL,
                            signature: a.signature.base64URL, userHandle: a.userID.isEmpty ? nil : a.userID.base64URL))
        try await API.shared.post("/api/auth/passkeys/login", LoginBody(credential: credential))
    }

    /// Adds a passkey on this device to the signed-in account.
    @MainActor
    static func register(name: String) async throws -> MorePasskey {
        let options: CreationOptions = try await API.shared.post("/api/auth/passkeys/creation-options", as: CreationOptions.self)
        guard let challenge = Data(base64URL: options.challenge), let userID = Data(base64URL: options.user.id) else { throw PasskeyError.badOptions }
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: try relyingParty(options.rp?.id))
        let request = provider.createCredentialRegistrationRequest(challenge: challenge, name: options.user.name, userID: userID)
        request.displayName = options.user.displayName
        request.excludedCredentials = (options.excludeCredentials ?? []).compactMap { d in
            Data(base64URL: d.id).map { ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0) }
        }
        if let uv = options.authenticatorSelection?.userVerification { request.userVerificationPreference = .init(rawValue: uv) }

        PasskeyRun.cancelAutoFill()
        let authorization = try await PasskeyRun(request).perform(autoFill: false)
        guard let r = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialRegistration,
              let attestation = r.rawAttestationObject else { throw PasskeyError.unexpected }
        let credential = CredentialJSON(
            id: r.credentialID.base64URL, rawId: r.credentialID.base64URL,
            response: .init(clientDataJSON: r.rawClientDataJSON.base64URL, attestationObject: attestation.base64URL, transports: ["internal", "hybrid"]))
        return try await API.shared.post("/api/auth/passkeys", RegisterBody(credential: credential, name: name), as: MorePasskey.self)
    }

    /// A friendly message for a failed passkey attempt, or nil when the person just cancelled.
    static func message(for error: Error) -> String? {
        if error is CancellationError { return nil }
        if let e = error as? ASAuthorizationError {
            switch e.code {
            case .canceled: return nil
            case .matchedExcludedCredential: return "This iPhone already has a FORMA passkey."
            case .failed, .notHandled, .invalidResponse:
                return "Passkeys aren't set up for this server on this iPhone yet (\(e.localizedDescription))."
            default: return e.localizedDescription
            }
        }
        if let e = error as? APIError {
            if e.status == 401 { return "That passkey didn't work. Try again or use your password." }
            if e.status == 429 { return "Too many tries. Wait a minute." }
            return e.message
        }
        return error.localizedDescription
    }

    private static func relyingParty(_ fromServer: String?) throws -> String {
        if let rp = fromServer?.trimmingCharacters(in: .whitespaces), !rp.isEmpty { return rp }
        guard let host = Config.baseURL.host, Config.hasServer else { throw PasskeyError.noServer }
        return host
    }

    // MARK: JSON (WebAuthn's standard JSON shapes)

    struct Descriptor: Decodable, Sendable { let id: String }
    struct RequestOptions: Decodable, Sendable {
        let challenge: String
        let rpId: String?
        let userVerification: String?
        let allowCredentials: [Descriptor]?
    }
    struct CreationOptions: Decodable, Sendable {
        struct RP: Decodable, Sendable { let id: String? }
        struct User: Decodable, Sendable { let id: String; let name: String; let displayName: String? }
        struct Selection: Decodable, Sendable { let userVerification: String? }
        let challenge: String
        let rp: RP?
        let user: User
        let excludeCredentials: [Descriptor]?
        let authenticatorSelection: Selection?
    }
    struct CredentialJSON: Encodable, Sendable {
        struct Response: Encodable, Sendable {
            let clientDataJSON: String
            var authenticatorData: String? = nil
            var signature: String? = nil
            var userHandle: String? = nil
            var attestationObject: String? = nil
            var transports: [String]? = nil
        }
        let id: String
        let rawId: String
        let type = "public-key"
        let authenticatorAttachment = "platform"
        let clientExtensionResults: [String: String] = [:]
        let response: Response
    }
    private struct LoginBody: Encodable, Sendable { let credential: CredentialJSON }
    private struct RegisterBody: Encodable, Sendable { let credential: CredentialJSON; let name: String }
}

enum PasskeyError: LocalizedError {
    case noServer, badOptions, unexpected
    var errorDescription: String? {
        switch self {
        case .noServer: return "Enter your FORMA address first."
        case .badOptions: return "FORMA sent a passkey request this iPhone can't read."
        case .unexpected: return "The passkey response was incomplete. Try again."
        }
    }
}

/// One ASAuthorizationController run bridged to async/await. Keeps itself alive until the delegate answers;
/// cancelling the awaiting task cancels the controller (and so dismisses AutoFill suggestions).
private final class PasskeyRun: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private let controller: ASAuthorizationController
    private var continuation: CheckedContinuation<ASAuthorization, Error>?
    private var keepAlive: PasskeyRun?
    private var autoFill = false
    nonisolated(unsafe) private static weak var currentAutoFill: PasskeyRun?

    init(_ request: ASAuthorizationRequest) {
        controller = ASAuthorizationController(authorizationRequests: [request])
        super.init()
        controller.delegate = self
        controller.presentationContextProvider = self
    }

    /// A pending AutoFill request holds the server's challenge cookie; a new request replaces both.
    @MainActor static func cancelAutoFill() { currentAutoFill?.controller.cancel() }

    @MainActor
    func perform(autoFill: Bool) async throws -> ASAuthorization {
        self.autoFill = autoFill
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<ASAuthorization, Error>) in
                continuation = c
                keepAlive = self
                if autoFill {
                    PasskeyRun.currentAutoFill = self
                    controller.performAutoFillAssistedRequests()
                } else {
                    controller.performRequests()
                }
            }
        } onCancel: { [weak self] in
            DispatchQueue.main.async { self?.controller.cancel() }
        }
    }

    private func finish(_ result: Result<ASAuthorization, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        if PasskeyRun.currentAutoFill === self { PasskeyRun.currentAutoFill = nil }
        keepAlive = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        finish(.success(authorization))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        finish(.failure(error))
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let active = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            return active?.windows.first { $0.isKeyWindow } ?? active?.windows.first ?? ASPresentationAnchor()
        }
    }
}

extension Data {
    init?(base64URL s: String) {
        var b64 = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        self.init(base64Encoded: b64)
    }

    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
