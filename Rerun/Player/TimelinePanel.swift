import SwiftUI

/// Stills from across the whole video. Pick one to jump there.
struct TimelinePanel: View {
    let frames: [Storyboard.Frame]
    let chapters: [Chapter]
    let currentTime: () -> Double
    let onSelect: (Double) -> Void

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 32) {
                    ForEach(frames) { frame in
                        Button {
                            onSelect(frame.time)
                        } label: {
                            VStack(alignment: .leading, spacing: 16) {
                                Still(frame: frame)
                                    .frame(width: 280, height: 158)
                                    .clipShape(.rect(cornerRadius: 14))
                                    .hoverEffect(.highlight)
                                HStack(spacing: 10) {
                                    Text(frame.time.asClock)
                                        .monospacedDigit()
                                    Text(chapter(at: frame.time))
                                        .foregroundStyle(.secondary)
                                }
                                .font(.caption2)
                                .lineLimit(1)
                                .frame(width: 280, alignment: .leading)
                            }
                        }
                        .modifier(ProbeButton())
                        .id(frame.id)
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 26)
            }
            .scrollIndicators(.hidden)
            .modifier(ProbePanel())
            .onAppear {
                let now = currentTime()
                if let nearest = frames.last(where: { $0.time <= now }) {
                    reader.scrollTo(nearest.id, anchor: .center)
                }
            }
        }
    }

    private func chapter(at time: Double) -> String {
        guard chapters.count > 1 else { return "" }
        return chapters.last { $0.start <= time }?.title ?? ""
    }
}

private struct Still: View {
    let frame: Storyboard.Frame
    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.08))
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .task { image = await ImageStore.still(frame) }
    }
}

private let probePanel = ProcessInfo.processInfo.environment["RERUN_PANEL"] ?? "glass"

private struct ProbePanel: ViewModifier {
    func body(content: Content) -> some View {
        if probePanel == "glass" {
            content.glass(in: .rect(cornerRadius: 44)).clipShape(.rect(cornerRadius: 44))
        } else {
            content
        }
    }
}

private struct ProbeButton: ViewModifier {
    func body(content: Content) -> some View {
        if probePanel == "card" { content.buttonStyle(.card) } else { content.buttonStyle(.borderless) }
    }
}
