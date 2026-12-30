import SwiftUI
import UIKit

/// tvOS draws an arrow beside its collapsed sidebar and has no setting to remove it, so this
/// finds the arrow and hides it. If Apple changes how the arrow is drawn, nothing gets found
/// and it simply comes back. The sidebar itself isn't touched.
@MainActor
enum SidebarArrow {
    /// The strip of screen left of the sidebar's label, where only the arrow is drawn.
    private static let corner = CGRect(x: 20, y: 50, width: 30, height: 60)

    #if DEBUG
    /// Lists everything drawn near the corner.
    static func dump() {
        guard let path = ProcessInfo.processInfo.environment["RERUN_DUMP"] else { return }
        var lines: [String] = []
        // Layers too, because SwiftUI draws some symbols without a view of their own.
        func visit(_ layer: CALayer, _ depth: Int, _ window: UIWindow) {
            let frame = layer.convert(layer.bounds, to: window.layer)
            if frame.width > 0, frame.width < 260, frame.minX < 70, frame.maxX > 20, frame.minY < 110, frame.maxY > 50 {
                let owner = (layer.delegate as? UIView).map { "\(type(of: $0))" } ?? "-"
                lines.append("DUMP \(depth) \(type(of: layer)) owner \(owner.prefix(90)) \(frame) opacity \(layer.opacity) contents \(layer.contents != nil)")
            }
            for child in layer.sublayers ?? [] { visit(child, depth + 1, window) }
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                lines.append("DUMP window \(type(of: window)) \(window.frame)")
                visit(window.layer, 0, window)
            }
        }
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
    #endif

    static func hide() {
        #if DEBUG
        defer { dump() }
        #endif
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { hide(in: window.layer, window: window.layer) }
        }
        CATransaction.commit()
    }

    private static func hide(in layer: CALayer, window: CALayer) {
        // The arrow is a thin shape that belongs to no view, just left of the label.
        if layer is CAShapeLayer, layer.delegate == nil {
            let frame = layer.convert(layer.bounds, to: window)
            if corner.contains(frame), frame.width < 20, frame.height > 15 { layer.opacity = 0 }
        }
        for child in layer.sublayers ?? [] { hide(in: child, window: window) }
    }
}

extension View {
    /// The sidebar only opens and closes when focus moves, so that's when to look.
    func hidesSidebarArrow() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIFocusSystem.didUpdateNotification)) { _ in
            Task { @MainActor in
                SidebarArrow.hide()
                // Look again once the sidebar has finished sliding shut.
                try? await Task.sleep(for: .milliseconds(400))
                SidebarArrow.hide()
            }
        }
    }
}
