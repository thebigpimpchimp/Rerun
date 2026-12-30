import SwiftUI

/// tvOS decides how far down the menu sits and has no setting for it, so this finds the bar and
/// draws it a little higher. If Apple changes how the bar is built, nothing gets found and it
/// stays where tvOS puts it.
@MainActor
enum MenuPosition {
    /// 40% of the gap above the menu, in points.
    private static let rise: CGFloat = 18

    /// Returns whether the bar was found.
    @discardableResult
    static func raise() -> Bool {
        var found = false
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where raise(in: window) { found = true }
        }
        return found
    }

    private static func raise(in view: UIView) -> Bool {
        if let bar = view as? UITabBar {
            // Only the bar's contents move, so tvOS can still slide the bar itself away.
            bar.layer.sublayerTransform = CATransform3DMakeTranslation(0, -rise, 0)
            return true
        }
        var found = false
        for child in view.subviews where raise(in: child) { found = true }
        return found
    }
}

extension View {
    func raisesMenu() -> some View {
        task {
            // The bar appears shortly after the app starts.
            for _ in 0..<40 {
                if MenuPosition.raise() || Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}
