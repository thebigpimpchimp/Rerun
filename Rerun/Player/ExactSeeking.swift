import AVFoundation

/// Apple's TV player lets a skip land wherever is quickest, which on Twitch can be several
/// seconds off. These make every skip and scrub land exactly where you asked.
final class ExactPlayer: AVPlayer {
    override func seek(to time: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime, completionHandler: @escaping (Bool) -> Void) {
        SeekLog.add("player", time, toleranceBefore, toleranceAfter)
        let exact = SeekLog.isExact
        super.seek(to: time, toleranceBefore: exact ? .zero : toleranceBefore, toleranceAfter: exact ? .zero : toleranceAfter, completionHandler: completionHandler)
    }

    override func seek(to time: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime) {
        SeekLog.add("player, no handler", time, toleranceBefore, toleranceAfter)
        let exact = SeekLog.isExact
        super.seek(to: time, toleranceBefore: exact ? .zero : toleranceBefore, toleranceAfter: exact ? .zero : toleranceAfter)
    }
}

final class ExactPlayerItem: AVPlayerItem {
    override func seek(to time: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime, completionHandler: ((Bool) -> Void)?) {
        SeekLog.add("item", time, toleranceBefore, toleranceAfter)
        let exact = SeekLog.isExact
        super.seek(to: time, toleranceBefore: exact ? .zero : toleranceBefore, toleranceAfter: exact ? .zero : toleranceAfter, completionHandler: completionHandler)
    }
}

enum SeekLog {
    nonisolated(unsafe) static var lines: [String] = []
    static let isExact = ProcessInfo.processInfo.environment["RERUN_EXACT"] != nil

    static func add(_ source: String, _ time: CMTime, _ before: CMTime, _ after: CMTime) {
        lines.append(String(format: "[%@ to %.2f, -%.2f +%.2f]", source, time.seconds, before.seconds, after.seconds))
    }
}
