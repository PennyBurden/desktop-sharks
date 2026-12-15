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

/// WindowServer replies arrive asynchronously so they cannot stall a frame.
@MainActor
final class DesktopPointer {
    private struct Snapshot {
        let covered: [CGRect]
        let primaryHeight: CGFloat
        let capturedAt: CFTimeInterval
    }

    private static let windowQueue = DispatchQueue(label: "desktop-sharks.cursor-windows", qos: .userInitiated)
    private let readBounds: @Sendable () -> [CGRect]?
    private var snapshot: Snapshot?
    private var lastRequest: CFTimeInterval = -.infinity
    private var isReading = false
    private var layoutRevision = 0

    init(readBounds: @escaping @Sendable () -> [CGRect]? = { DesktopPointer.coveringWindows() }) {
        self.readBounds = readBounds
    }

    func visiblePoint(in screen: CGRect) -> CGPoint? {
        let position = NSEvent.mouseLocation
        guard screen.contains(position) else { return nil }
        let now = CACurrentMediaTime()
        refreshIfNeeded(now: now)
        guard let snapshot, now - snapshot.capturedAt < 0.54 else { return nil }
        let quartz = CGPoint(x: position.x, y: snapshot.primaryHeight - position.y)
        return snapshot.covered.contains(where: { $0.contains(quartz) }) ? nil : position
    }

    func invalidate() {
        layoutRevision += 1
        snapshot = nil
        lastRequest = -.infinity
    }

    private func refreshIfNeeded(now: CFTimeInterval) {
        guard !isReading, now - lastRequest >= 0.18 else { return }
        isReading = true
        lastRequest = now
        let revision = layoutRevision
        Self.windowQueue.async { [weak self, readBounds] in
            let height = CGDisplayBounds(CGMainDisplayID()).height
            let frames = readBounds()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isReading = false
                guard revision == self.layoutRevision, let frames else { return }
                self.snapshot = Snapshot(covered: frames, primaryHeight: height, capturedAt: now)
            }
        }
    }

    private nonisolated static func coveringWindows() -> [CGRect]? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        let overlay = Int(CGWindowLevelForKey(.overlayWindow))
        return windows.compactMap { window in
            guard let layer = window[kCGWindowLayer as String] as? Int,
                  (0...overlay).contains(layer),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.25,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width > 16, rect.height > 12 else { return nil }
            return rect
        }
    }
}
