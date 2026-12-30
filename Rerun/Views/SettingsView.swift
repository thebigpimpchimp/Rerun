import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingForget = false
    @AppStorage(AdBlocker.settingKey) private var blocksAds = true

    var body: some View {
        VStack(spacing: 28) {
            if let account = model.account {
                Avatar(channel: account, size: 200)
                Text(account.name)
                    .font(.title2)
                    .bold()
                Text("\(model.library.subscriptions.count) subscriptions · \(model.library.following.count) followed channels")
                    .foregroundStyle(.secondary)
            } else {
                Text("You’re not signed in")
                    .font(.title2)
                    .bold()
                Text("Sign in for your subscriptions, the channels you follow and ad-free viewing where you subscribe.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 800)
            }

            VStack(spacing: 24) {
                if model.isSignedIn {
                    Button("Sign Out") { isConfirmingSignOut = true }
                } else {
                    Button("Sign In") { model.isSigningIn = true }
                }
                Button("Block Ads: \(blocksAds ? "On" : "Off")") { blocksAds.toggle() }
                Button("Clear Watch History") { isConfirmingForget = true }
            }
            .padding(.top, 28)

            Text("Rerun \(version) · Not made by or connected with Twitch")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog("Sign out of Twitch on this Apple TV?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { model.signOut() }
        }
        .confirmationDialog("Forget where you stopped in every video?", isPresented: $isConfirmingForget, titleVisibility: .visible) {
            Button("Clear Watch History", role: .destructive) { model.history.forgetAll() }
        } message: {
            Text("This only clears this Apple TV, not Twitch.")
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
