import SwiftUI

struct SignInView: View {
    private enum Phase: Equatable {
        case loading
        case waiting(TwitchSignIn.Code)
        case failed(String)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.loading
    @State private var attempt = 0

    var body: some View {
        HStack(spacing: 110) {
            VStack(alignment: .leading, spacing: 30) {
                Text("Sign in to Twitch")
                    .font(.title2)
                    .bold()
                Text("Scan the code with your phone, check that the letters match, and approve.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Or go to twitch.tv/activate in any browser and type the letters in.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Not Now") { dismiss() }
                    .otherButtonStyle()
                    .padding(.top, 20)
            }
            .frame(width: 720, alignment: .leading)

            codePanel
                .frame(width: 520, height: 620)
                .glass(in: .rect(cornerRadius: 48))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.16, blue: 0.24), Color(red: 0.04, green: 0.05, blue: 0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        }
        .task(id: attempt) { await signIn() }
    }

    @ViewBuilder
    private var codePanel: some View {
        switch phase {
        case .loading:
            ProgressView()
        case .waiting(let code):
            VStack(spacing: 34) {
                QRCode(url: code.url)
                    .frame(width: 380, height: 380)
                Text(code.user_code)
                    .font(.system(size: 56, weight: .bold, design: .monospaced))
                    .tracking(6)
                    .accessibilityIdentifier("sign-in-code")
            }
        case .failed(let message):
            VStack(spacing: 28) {
                Text(message)
                    .multilineTextAlignment(.center)
                Button("Try Again") { attempt += 1 }
                    .otherButtonStyle()
            }
            .padding(40)
        }
    }

    private func signIn() async {
        phase = .loading
        while !Task.isCancelled {
            do {
                let code = try await TwitchSignIn.requestCode()
                phase = .waiting(code)
                let token = try await TwitchSignIn.waitForApproval(of: code)
                phase = .loading
                try await model.finishSignIn(token: token)
                dismiss()
                return
            } catch TwitchSignIn.Problem.expired {
                continue // Swap in a fresh code.
            } catch TwitchSignIn.Problem.refused(let reason) {
                phase = .failed("Twitch turned the sign-in down: \(reason).")
                return
            } catch {
                if !Task.isCancelled { phase = .failed(error.localizedDescription) }
                return
            }
        }
    }
}
