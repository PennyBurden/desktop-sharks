import AppKit
import Combine
import OSLog
import QuartzCore

private final class WallpaperWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class DesktopSurface {
    private struct CharacterTexture: Equatable {
        let frame: CGRect
        let scale: CGFloat
        let wallpaper: DesktopWallpaper
    }

    private static let textureQueue = DispatchQueue(label: "desktop-sharks.characters", qos: .userInitiated)
    private static let wallpaperLog = Logger(subsystem: "local.desktop-sharks.ascii", category: "wallpaper")
    let window: NSWindow
    let motion: SchoolMotion
    private let displayID: CGDirectDisplayID
    private(set) var refreshRate: Int
    private(set) var measuredFPS: Int?
    private let artwork: SharkArtwork
    private let pointer: DesktopPointer
    private var screen: NSScreen
    private let canvas = CALayer()
    private var sharedField: DesktopCharacters.Texture?
    private var requestedTexture: CharacterTexture?
    private var textureSequence = 0
    private var lastWallpaperSample: CFTimeInterval = -.infinity
    private var readingWallpaper = false
    private(set) var wallpaperStatus = WallpaperSamplingStatus.staticImage
    private var sprites: [Int: SharkSprite] = [:]
    private var viewpoint: SharkViewpoint
    private var cursorInteraction: Bool
    private var clock: (any DisplayAnimation)?
    private var previousFrame: CFTimeInterval?
    private var measurementStart: CFTimeInterval = 0
    private var frameCount = 0
    var didMeasure: (() -> Void)?
    var isVisible: Bool { window.occlusionState.contains(.visible) }

    init(displayID: CGDirectDisplayID, screen: NSScreen, settings: SchoolConfiguration,
         artwork: SharkArtwork, pointer: DesktopPointer) {
        self.displayID = displayID
        self.artwork = artwork
        self.pointer = pointer
        self.screen = screen
        motion = SchoolMotion(size: screen.frame.size)
        refreshRate = max(1, screen.maximumFramesPerSecond)
        viewpoint = settings.viewpoint
        cursorInteraction = settings.reactsToCursor
        window = WallpaperWindow(contentRect: screen.frame, styleMask: .borderless,
                                 backing: .buffered, defer: false, screen: screen)
        window.title = "桌面鲨鱼"
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isExcludedFromWindowsMenu = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.isRestorable = false
        window.setFrame(screen.frame, display: false)

        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.autoresizingMask = [.width, .height]
        view.layer = canvas
        view.wantsLayer = true
        canvas.isOpaque = false
        canvas.masksToBounds = true
        canvas.frame = view.bounds
        window.contentView = view
        apply(settings, firstTime: true)
        window.orderFrontRegardless()
        refreshWallpaper()
    }

    func resize(to screen: NSScreen) {
        self.screen = screen
        let rate = max(1, screen.maximumFramesPerSecond)
        if rate != refreshRate {
            setAnimating(false)
            refreshRate = rate
        }
        window.setFrame(screen.frame, display: false)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.frame = CGRect(origin: .zero, size: screen.frame.size)
        CATransaction.commit()
        motion.setSize(screen.frame.size)
        render()
        refreshWallpaper()
    }

    func refreshWallpaper() {
        guard !sprites.isEmpty else { return }
        let wallpaper = DesktopWallpaper(screen: screen, previous: requestedTexture?.wallpaper)
        let request = CharacterTexture(frame: screen.frame, scale: min(screen.backingScaleFactor, 2),
                                       wallpaper: wallpaper)
        if request != requestedTexture {
            requestedTexture = request
            lastWallpaperSample = -.infinity
            wallpaperStatus = wallpaper.requiresRenderedImage ? .reading : .staticImage
            buildCharacterField(request, from: nil)
        }
        guard wallpaper.requiresRenderedImage else { return }
        guard #available(macOS 14, *) else {
            wallpaperStatus = .unsupported
            return
        }
        guard RenderedWallpaper.hasAccess else {
            if wallpaperStatus != .permissionRequired {
                if lastWallpaperSample.isFinite {
                    lastWallpaperSample = -.infinity
                    buildCharacterField(request, from: nil)
                }
                Self.wallpaperLog.info("The wallpaper provider needs rendered wallpaper access.")
                wallpaperStatus = .permissionRequired
            }
            return
        }
        if wallpaperStatus == .permissionRequired { wallpaperStatus = .reading }

        let now = CACurrentMediaTime()
        guard isVisible, !readingWallpaper, now - lastWallpaperSample >= 3.0 else { return }
        lastWallpaperSample = now
        readingWallpaper = true
        let id = displayID
        let sequence = textureSequence
        Task { [weak self] in
            let image = await RenderedWallpaper.image(for: id)
            guard let self else { return }
            self.readingWallpaper = false
            guard sequence == self.textureSequence else { return }
            guard let image else {
                if self.wallpaperStatus != .unavailable {
                    Self.wallpaperLog.warning("The system-rendered wallpaper is currently unavailable.")
                    self.wallpaperStatus = .unavailable
                }
                return
            }
            self.buildCharacterField(request, from: image)
        }
    }

    private func buildCharacterField(_ request: CharacterTexture, from wallpaper: CGImage?) {
        textureSequence += 1
        let sequence = textureSequence
        let previous = sharedField
        Self.textureQueue.async { [weak self] in
            let field = DesktopCharacters.makeTexture(frame: request.frame, scale: request.scale,
                                                       wallpaper: request.wallpaper, renderedImage: wallpaper,
                                                       reusing: previous)
            DispatchQueue.main.async { [weak self] in
                guard let self, sequence == self.textureSequence else { return }
                if wallpaper != nil {
                    guard field != nil else {
                        self.wallpaperStatus = .unavailable
                        return
                    }
                    if self.wallpaperStatus != .live {
                        Self.wallpaperLog.info("Using the system-rendered wallpaper for character contrast.")
                        self.wallpaperStatus = .live
                    }
                }
                let image = field?.image
                guard self.sharedField?.image !== image else { return }
                self.sharedField = field
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for sprite in self.sprites.values { sprite.updateField(image) }
                CATransaction.commit()
            }
        }
    }

    func apply(_ settings: SchoolConfiguration, firstTime: Bool = false) {
        viewpoint = settings.viewpoint
        cursorInteraction = settings.reactsToCursor
        motion.apply(settings, initial: firstTime)
        let living = Set(motion.fish.map(\.id))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in Array(sprites.keys) where !living.contains(id) {
            sprites.removeValue(forKey: id)?.layer.removeFromSuperlayer()
        }
        for shark in motion.fish where sprites[shark.id] == nil {
            let sprite = SharkSprite(species: shark.species)
            sprite.updateField(sharedField?.image)
            sprites[shark.id] = sprite
            canvas.addSublayer(sprite.layer)
        }
        CATransaction.commit()
        if sprites.isEmpty {
            if requestedTexture != nil {
                requestedTexture = nil
                sharedField = nil
                textureSequence += 1
            }
            return
        }
        if clock == nil { render() }
    }

    func setAnimating(_ enabled: Bool) {
        if enabled, clock == nil {
            previousFrame = nil
            measurementStart = CACurrentMediaTime()
            frameCount = 0
            let frame: (CFTimeInterval) -> Void = { [weak self] timestamp in self?.advance(timestamp) }
            if #available(macOS 14, *) {
                clock = ScreenDisplayAnimation(screen: screen, frame: frame)
            } else {
                clock = TimerDisplayAnimation(refreshRate: refreshRate, frame: frame)
            }
        } else if !enabled, clock != nil {
            clock?.stop()
            clock = nil
            measuredFPS = nil
        }
    }

    private func advance(_ timestamp: CFTimeInterval) {
        let step = previousFrame.map { timestamp - $0 } ?? 1 / Double(refreshRate)
        previousFrame = timestamp
        let windowFrame = screen.frame
        var mouse: CGPoint?
        if cursorInteraction, let location = pointer.visiblePoint(in: windowFrame) {
            mouse = CGPoint(x: location.x - windowFrame.minX, y: location.y - windowFrame.minY)
        }
        motion.advance(seconds: step, pointer: mouse)
        render()
        frameCount += 1
        let now = CACurrentMediaTime()
        let interval = now - measurementStart
        if interval >= 1.05 {
            measuredFPS = min(refreshRate, Int((Double(frameCount) / interval).rounded()))
            didMeasure?()
            frameCount = 0
            measurementStart = now
        }
    }

    private func render() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = min(screen.backingScaleFactor, 2)
        for shark in motion.fish {
            sprites[shark.id]?.render(shark, viewpoint: viewpoint, size: motion.size,
                                      scale: scale, artwork: artwork)
        }
        CATransaction.commit()
    }
}

@MainActor
final class DesktopAquarium: NSObject {
    private let settings: SchoolSettings
    private let artwork: SharkArtwork
    private let pointer = DesktopPointer()
    private var configuration: SchoolConfiguration
    private var displays: [CGDirectDisplayID: DesktopSurface] = [:]
    private var observations: Set<AnyCancellable> = []
    private var isPaused = false
    private var screensAsleep = false
    private var sessionIsActive = true
    private var wallpaperClock: Timer?

    init(settings: SchoolSettings, artwork: SharkArtwork) {
        self.settings = settings
        self.artwork = artwork
        configuration = settings.configuration
        super.init()

        settings.$configuration.dropFirst().sink { [weak self] configuration in
            self?.apply(configuration)
        }.store(in: &observations)
        settings.$isPaused.dropFirst().sink { [weak self] paused in
            self?.isPaused = paused
            self?.refreshClocks()
        }.store(in: &observations)

        let app = NotificationCenter.default
        app.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.refreshDisplays() }
            .store(in: &observations)
        app.publisher(for: NSWindow.didChangeOcclusionStateNotification)
            .sink { [weak self] note in
                if note.object is WallpaperWindow { self?.refreshClocks() }
            }.store(in: &observations)

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.screensDidSleepNotification)
            .merge(with: workspace.publisher(for: NSWorkspace.willSleepNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.setScreensAsleep(true) }.store(in: &observations)
        workspace.publisher(for: NSWorkspace.screensDidWakeNotification)
            .merge(with: workspace.publisher(for: NSWorkspace.didWakeNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.setScreensAsleep(false) }.store(in: &observations)
        workspace.publisher(for: NSWorkspace.sessionDidResignActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.sessionIsActive = false
                self?.refreshClocks()
            }.store(in: &observations)
        workspace.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.sessionIsActive = true
                self?.refreshDisplays()
            }.store(in: &observations)
        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.pointer.invalidate()
                self?.pollWallpaper()
                self?.refreshClocks()
            }.store(in: &observations)

        refreshDisplays()
    }

    private func apply(_ configuration: SchoolConfiguration) {
        self.configuration = configuration
        for surface in displays.values { surface.apply(configuration) }
        refreshClocks()
    }

    private func refreshDisplays() {
        pointer.invalidate()
        let current = NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, NSScreen)? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            return (number.uint32Value, screen)
        }
        let ids = Set(current.map { $0.0 })
        for id in Array(displays.keys) where !ids.contains(id) {
            if let surface = displays.removeValue(forKey: id) {
                surface.setAnimating(false)
                surface.window.orderOut(nil)
            }
        }
        for (id, screen) in current {
            if let surface = displays[id] {
                surface.resize(to: screen)
            } else {
                let surface = DesktopSurface(displayID: id, screen: screen, settings: configuration,
                                             artwork: artwork, pointer: pointer)
                surface.didMeasure = { [weak self] in self?.reportFPS() }
                displays[id] = surface
            }
        }
        refreshClocks()
    }

    private func setScreensAsleep(_ asleep: Bool) {
        screensAsleep = asleep
        if asleep { refreshClocks() } else { refreshDisplays() }
    }

    private func refreshClocks() {
        let isShowing = !screensAsleep && sessionIsActive && configuration.total > 0
        for surface in displays.values {
            surface.setAnimating(isShowing && !isPaused && surface.isVisible)
        }
        if isShowing && wallpaperClock == nil {
            pollWallpaper()
            let timer = Timer(timeInterval: 1.2, target: self, selector: #selector(pollWallpaper),
                              userInfo: nil, repeats: true)
            timer.tolerance = 0.18
            RunLoop.main.add(timer, forMode: .common)
            wallpaperClock = timer
        } else if !isShowing {
            wallpaperClock?.invalidate()
            wallpaperClock = nil
        }
        reportFPS()
        reportWallpaperStatus()
    }

    private func reportFPS() {
        let primary = displays[CGMainDisplayID()] ?? displays.values.first
        let status = primary.map { AnimationStatus(refreshRate: $0.refreshRate, framesPerSecond: $0.measuredFPS) }
        if settings.animationStatus != status { settings.animationStatus = status }
    }

    @objc private func pollWallpaper() {
        for surface in displays.values { surface.refreshWallpaper() }
        reportWallpaperStatus()
    }

    private func reportWallpaperStatus() {
        let states = displays.values.map(\.wallpaperStatus)
        let ordered: [WallpaperSamplingStatus] = [.permissionRequired, .unsupported, .unavailable,
                                                  .reading, .live, .staticImage]
        let status = configuration.total > 0 ? ordered.first(where: states.contains) : nil
        if settings.wallpaperSamplingStatus != status { settings.wallpaperSamplingStatus = status }
    }
}
