import SwiftUI

extension View {
    /// Liquid Glass where the Apple TV has it, frosted material where it doesn't.
    @ViewBuilder
    func glass(in shape: some Shape) -> some View {
        if #available(tvOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }

    /// The filled button on a screen, the one you most likely want.
    @ViewBuilder
    func mainButtonStyle() -> some View {
        if #available(tvOS 26.0, *) {
            buttonStyle(.glassProminent).tint(.white.opacity(0.28))
        } else {
            buttonStyle(.borderedProminent).tint(.white.opacity(0.28))
        }
    }

    @ViewBuilder
    func otherButtonStyle() -> some View {
        if #available(tvOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

/// A picture that fades into blur towards the bottom, behind a page.
struct Backdrop: View {
    let url: URL?
    /// Blurs the whole picture, for when the page has scrolled over it.
    var isCovered = false

    var body: some View {
        RemoteImage(url: url, maxPixels: 1920)
            .overlay {
                Rectangle()
                    .fill(.regularMaterial)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.2),
                                .init(color: .black.opacity(isCovered ? 1 : 0.35), location: 0.42),
                                .init(color: .black.opacity(isCovered ? 1 : 0), location: 0.62),
                            ],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    }
            }
            .overlay {
                LinearGradient(
                    colors: [.black.opacity(isCovered ? 0.55 : 0.6), .black.opacity(isCovered ? 0.55 : 0)],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                )
            }
            .background(.black)
            .ignoresSafeArea()
    }
}
