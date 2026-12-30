import Foundation

/// Makes skips longer the more often you press in a row, up to two and a half minutes a press.
struct SkipAccelerator {
    /// Seconds for the first press, the second, and so on. The last one repeats.
    static let steps: [Double] = [10, 10, 10, 30, 30, 60, 60, 120, 150]
    /// How soon the next press has to come to count as the same run.
    static let pause = 1.0

    private var count = 0
    private var direction = 0.0
    private var lastPress = -Double.infinity
    private var lastTarget = 0.0

    /// Where to go when the player wants to move between two times, or nil to let it.
    mutating func target(from old: Double, to new: Double, now: Double) -> Double? {
        let change = new - old
        let heading: Double = change < 0 ? -1 : 1
        let isInRun = count > 0 && now - lastPress < Self.pause && heading == direction
        // Anything other than a ten-second hop is scrubbing or a chapter. During a run the
        // player can be a few presses behind, so its idea of the distance varies.
        guard isInRun || (5...15).contains(abs(change)) else {
            count = 0
            return nil
        }
        let start = isInRun ? lastTarget : old
        count = isInRun ? count + 1 : 1
        direction = heading
        lastPress = now
        lastTarget = max(0, start + heading * Self.steps[min(count, Self.steps.count) - 1])
        return lastTarget
    }
}
