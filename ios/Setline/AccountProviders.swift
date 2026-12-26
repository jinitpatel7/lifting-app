import AuthenticationServices
import CryptoKit
import SwiftUI
import UIKit

@MainActor
private func accountWindow() -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
}

/// Apple's own sign-in sheet.
@MainActor
final class AccountAppleFlow: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var waiting: CheckedContinuation<String, Error>?

    /// The identity token and the nonce it was bound to.
    func start() async throws -> (token: String, nonce: String) {
        guard waiting == nil else { throw SupabaseError.cancelled }
        let nonce = SupabaseClient.random().hex
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.email]
        request.nonce = Data(SHA256.hash(data: Data(nonce.utf8))).hex
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        let token = try await withCheckedThrowingContinuation { waiting = $0; controller.performRequests() }
        return (token, nonce)
    }

    private func finish(_ result: Result<String, Error>) { waiting?.resume(with: result); waiting = nil }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor { accountWindow() }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let data = (authorization.credential as? ASAuthorizationAppleIDCredential)?.identityToken, let token = String(data: data, encoding: .utf8) else {
            return finish(.failure(SupabaseError.invalidResponse))
        }
        finish(.success(token))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        finish(.failure(cancelled ? SupabaseError.cancelled : SupabaseError.service(code: "provider_disabled", status: 0)))
    }
}

/// Google in the system's sign-in browser. The app never sees the Google password.
@MainActor
final class AccountWebFlow: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func start(_ attempt: OAuthAttempt) async throws -> URL {
        guard session == nil else { throw SupabaseError.cancelled }
        defer { session = nil }
        return try await withCheckedThrowingContinuation { waiting in
            let session = ASWebAuthenticationSession(url: attempt.url, callbackURLScheme: OAuthAttempt.scheme) { url, error in
                if let url { waiting.resume(returning: url) }
                else { waiting.resume(throwing: (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin ? SupabaseError.cancelled : SupabaseError.badCallback) }
            }
            session.presentationContextProvider = self
            self.session = session
            session.start()
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { accountWindow() }
}

/// Apple's system-drawn button, in the style its guidelines ask for on each background.
struct AccountAppleButton: View {
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View { Control(dark: scheme == .dark, action: action).id(scheme).frame(height: 48).frame(maxWidth: .infinity) }

    private struct Control: UIViewRepresentable {
        let dark: Bool
        let action: () -> Void

        func makeCoordinator() -> Target { Target() }
        func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
            let button = ASAuthorizationAppleIDButton(type: .continue, style: dark ? .white : .black)
            button.cornerRadius = panelRadius
            button.addTarget(context.coordinator, action: #selector(Target.tap), for: .touchUpInside)
            return button
        }
        func updateUIView(_ view: ASAuthorizationAppleIDButton, context: Context) {
            context.coordinator.action = action
            view.isEnabled = context.environment.isEnabled
        }
        func sizeThatFits(_ proposal: ProposedViewSize, uiView: ASAuthorizationAppleIDButton, context: Context) -> CGSize? { CGSize(width: proposal.width ?? 300, height: 48) }

        @MainActor final class Target: NSObject {
            var action: () -> Void = {}
            @objc func tap() { action() }
        }
    }
}

/// Google's button colours and mark, at the same size as Apple's.
struct AccountGoogleButton: View {
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                AccountGoogleMark().frame(width: 18, height: 18)
                Text("Continue with Google").font(.system(size: 18, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(Color(hex: scheme == .dark ? 0xE3E3E3 : 0x1F1F1F))
            .background(Color(hex: scheme == .dark ? 0x131314 : 0xFFFFFF), in: RoundedRectangle(cornerRadius: panelRadius))
            .overlay { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(Color(hex: scheme == .dark ? 0x8E918F : 0x747775)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AccountGoogleMark: View {
    var body: some View {
        ZStack {
            piece([[24, 9.5], [27.54, 9.5, 30.71, 10.72, 33.21, 13.1], [40.06, 6.25], [35.9, 2.38, 30.47, 0, 24, 0], [14.62, 0, 6.51, 5.38, 2.56, 13.22], [10.54, 19.41], [12.43, 13.72, 17.74, 9.5, 24, 9.5]], 0xEA4335)
            piece([[46.98, 24.55], [46.98, 22.98, 46.83, 21.46, 46.6, 20], [24, 20], [24, 29.02], [36.94, 29.02], [36.36, 31.98, 34.68, 34.5, 32.16, 36.2], [39.89, 42.2], [44.4, 38.02, 46.98, 31.84, 46.98, 24.55]], 0x4285F4)
            piece([[10.53, 28.59], [10.05, 27.14, 9.77, 25.6, 9.77, 24], [9.77, 22.4, 10.04, 20.86, 10.53, 19.41], [2.55, 13.22], [0.92, 16.46, 0, 20.12, 0, 24], [0, 27.88, 0.92, 31.54, 2.56, 34.78], [10.53, 28.59]], 0xFBBC05)
            piece([[24, 48], [30.48, 48, 35.93, 45.87, 39.89, 42.19], [32.16, 36.19], [30.01, 37.64, 27.24, 38.49, 24, 38.49], [17.74, 38.49, 12.43, 34.27, 10.53, 28.58], [2.55, 34.77], [6.51, 42.62, 14.62, 48, 24, 48]], 0x34A853)
        }
        .accessibilityHidden(true)
    }

    private func piece(_ values: [[Double]], _ color: UInt32) -> some View { Piece(values: values).fill(Color(hex: color)) }

    /// Two numbers move or draw a line, six draw a curve, on a 48 point grid.
    private struct Piece: Shape {
        let values: [[Double]]
        func path(in rect: CGRect) -> Path {
            func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x / 48 * rect.width, y: rect.minY + y / 48 * rect.height) }
            var path = Path()
            for value in values {
                if value.count == 6 { path.addCurve(to: point(value[4], value[5]), control1: point(value[0], value[1]), control2: point(value[2], value[3])) }
                else if path.isEmpty { path.move(to: point(value[0], value[1])) }
                else { path.addLine(to: point(value[0], value[1])) }
            }
            path.closeSubpath()
            return path
        }
    }
}
