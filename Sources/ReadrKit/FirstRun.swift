import Foundation

/// What to do at launch, decided from one flag. Pure, so it is tested without AppKit.
public enum FirstRun {
    public enum Action: Equatable, Sendable { case showTutorial, nothing }

    public static let launchedBeforeKey = "general.launchedBefore"

    /// A true first launch opens the tutorial. Everyone who has launched before sees nothing,
    /// including people who upgrade from a build that only opened Settings.
    public static func action(launchedBefore: Bool) -> Action {
        launchedBefore ? .nothing : .showTutorial
    }

    /// Reads the flag, records the launch, and returns what to do.
    public static func consume(_ store: UserDefaults = .standard) -> Action {
        let action = action(launchedBefore: store.bool(forKey: launchedBeforeKey))
        store.set(true, forKey: launchedBeforeKey)
        return action
    }
}

/// Notifications that cross feature boundaries without the features knowing each other.
public enum ReadrNotification {
    /// Posted when the pacer guide comes up. `userInfo["x"]` and `["y"]` hold the start point
    /// in CoreGraphics global points (y down).
    public static let pacerDidActivate = Notification.Name("readr.pacer.didActivate")

    /// The start point carried by a `pacerDidActivate` notification.
    public static func point(of note: Notification) -> CGPoint? {
        guard let x = note.userInfo?["x"] as? Double, let y = note.userInfo?["y"] as? Double else { return nil }
        return CGPoint(x: x, y: y)
    }

    /// Converts an AppKit frame (y up, origin at the bottom of the primary screen) to
    /// CoreGraphics global points (y down).
    public static func globalRect(fromAppKit r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }
}
