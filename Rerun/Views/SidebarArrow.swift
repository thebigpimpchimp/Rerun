import SwiftUI
import UIKit

/// tvOS draws an arrow beside its collapsed sidebar and has no setting to remove it, so this
/// finds the arrow and hides it. If Apple changes how the arrow is drawn, nothing gets found
/// and it simply comes back. The sidebar itself isn't touched.
@MainActor
enum SidebarArrow {
    /// The strip of screen left of the sidebar's label, where only the arrow is drawn.
    private static let corner = CGRect(x: 0, y: 40, width: 58, height: 90)

    #if DEBUG
    /// Lists everything drawn near the corner.
    static func dump() {
        guard let path = ProcessInfo.processInfo.environment["RERUN_DUMP"] else { return }
        var lines: [String] = []
        func visit(_ view: UIView, _ depth: Int, _ window: UIWindow) {
            let frame = view.convert(view.bounds, to: window)
            if frame.minX < 70, frame.minY < 140, frame.maxY > 30, frame.width < 700 {
                let image = (view as? UIImageView)?.image?.description ?? ""
                lines.append("DUMP \(depth) \(type(of: view)) \(frame) alpha \(view.alpha) hidden \(view.isHidden) contents \(view.layer.contents != nil) sublayers \(view.layer.sublayers?.count ?? 0) \(image)")
            }
            for child in view.subviews { visit(child, depth + 1, window) }
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { visit(window, 0, window) }
        }
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
    #endif

    static func hide() {
        #if DEBUG
        defer { dump() }
        #endif
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { hide(in: window, window: window) }
        }
    }

    private static func hide(in view: UIView, window: UIWindow) {
        if view is UIImageView {
            let frame = view.convert(view.bounds, to: window)
            if !frame.isEmpty, corner.contains(frame) { view.alpha = 0 }
        }
        for child in view.subviews { hide(in: child, window: window) }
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
