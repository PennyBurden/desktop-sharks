import AppKit
import QuartzCore

@MainActor
protocol DisplayAnimation: AnyObject {
    func stop()
}

@available(macOS 14.0, *)
@MainActor
final class ScreenDisplayAnimation: NSObject, DisplayAnimation {
    private var link: CADisplayLink?
    private let frame: (CFTimeInterval) -> Void

    init(screen: NSScreen, frame: @escaping (CFTimeInterval) -> Void) {
        self.frame = frame
        super.init()
        let rate = Float(max(1, screen.maximumFramesPerSecond))
        let displayLink = screen.displayLink(target: self, selector: #selector(drawFrame(_:)))
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, rate), maximum: rate, preferred: rate)
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func drawFrame(_ displayLink: CADisplayLink) {
        frame(displayLink.targetTimestamp)
    }
}

@MainActor
final class TimerDisplayAnimation: NSObject, DisplayAnimation {
    private var timer: Timer?
    private let frame: (CFTimeInterval) -> Void

    init(refreshRate: Int, frame: @escaping (CFTimeInterval) -> Void) {
        self.frame = frame
        super.init()
        let interval = 1 / Double(max(1, refreshRate))
        let timer = Timer(timeInterval: interval, target: self, selector: #selector(drawFrame),
                          userInfo: nil, repeats: true)
        timer.tolerance = interval * 0.09
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func drawFrame() { frame(CACurrentMediaTime()) }
}

/// Checks window geometry at low frequency. The animation never observes
/// clicks, keys or the contents of those windows.
@MainActor
final class DesktopPointer {
    private var covered: [CGRect] = []
    private var checkedAt: CFTimeInterval = -.infinity

    func visiblePoint() -> CGPoint? {
        let position = NSEvent.mouseLocation
        let now = CACurrentMediaTime()
        if now - checkedAt > 0.18 {
            checkedAt = now
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] ?? []
            covered = windows.compactMap { window in
                guard let layer = window[kCGWindowLayer as String] as? Int,
                      (0...Int(CGWindowLevelForKey(.overlayWindow))).contains(layer),
                      (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.25,
                      let bounds = window[kCGWindowBounds as String] as? [String: Any],
                      let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                      rect.width > 16, rect.height > 12 else { return nil }
                return rect
            }
        }
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let quartz = CGPoint(x: position.x, y: height - position.y)
        return covered.contains(where: { $0.contains(quartz) }) ? nil : position
    }
}
