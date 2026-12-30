import SwiftUI

/// tvOS draws an arrow beside its collapsed sidebar and has no setting to remove it, so this
/// finds the arrow and hides it. If Apple changes how the arrow is drawn, nothing gets found
/// and it simply comes back. The sidebar itself isn't touched.
@MainActor
enum SidebarArrow {
    /// The strip of screen left of the sidebar's label, where only the arrow is drawn.
    private static let corner = CGRect(x: 20, y: 50, width: 30, height: 60)

    static func hide() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { hide(in: window.layer, window: window.layer) }
        }
        CATransaction.commit()
    }

    private static func hide(in layer: CALayer, window: CALayer) {
        let frame = layer.convert(layer.bounds, to: window)
        if corner.contains(frame), frame.width > 0, frame.width < 20, frame.height > 15 { layer.opacity = 0 }
        for child in layer.sublayers ?? [] { hide(in: child, window: window) }
    }
}

extension View {
    func hidesSidebarArrow() -> some View {
        task {
            // The sidebar draws itself a few times while the app starts up.
            for _ in 0..<40 {
                SidebarArrow.hide()
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIFocusSystem.didUpdateNotification)) { _ in
            // After that it only opens and closes when focus moves. Look a few times while it slides.
            Task { @MainActor in
                for _ in 0..<6 {
                    SidebarArrow.hide()
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }
        }
    }
}
