import AppKit
import SwiftUI

@MainActor
final class SharkMenu: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let settingsWindow: NSWindow
    private var hasPositionedWindow: Bool

    init(settings: SchoolSettings, artwork: SharkArtwork) {
        let thumbnails = Dictionary(uniqueKeysWithValues: SharkSpecies.allCases.map { species in
            (species, artwork.sprite(for: species, projection: .overhead, phase: 3))
        })
        let host = NSHostingController(
            rootView: SharkControls(settings: settings, thumbnails: thumbnails)
        )
        let initialSize = NSSize(width: 398, height: 565)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: initialSize),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        // The window controls the viewport. Changes to the scrollable content
        // should not resize or move the window.
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(initialSize)
        window.contentMinSize = NSSize(width: 310, height: 235)
        window.title = "桌面鲨鱼设置"
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let frameName = NSWindow.FrameAutosaveName("DesktopSharksSettings")
        hasPositionedWindow = window.setFrameUsingName(frameName)
        window.setFrameAutosaveName(frameName)
        settingsWindow = window
        super.init()

        if let button = item.button {
            button.image = SharkArtwork.statusImage()
            button.imagePosition = .imageOnly
            button.toolTip = "打开桌面鲨鱼设置"
            button.setAccessibilityLabel("桌面鲨鱼")
            button.target = self
            button.action = #selector(openSettings)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
    }

    @objc func openSettings() {
        let sender = item.button
        let pointer = NSEvent.mouseLocation
        let pointingScreen = NSScreen.screens.first { $0.frame.contains(pointer) }
        let windowScreen = settingsWindow.isVisible ? settingsWindow.screen : nil
        if let screen = windowScreen ?? sender?.window?.screen ?? pointingScreen ?? NSScreen.main {
            fitWindow(to: screen)
        }
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        settingsWindow.makeKeyAndOrderFront(sender)
    }

    @objc private func screensChanged() {
        guard settingsWindow.isVisible, let screen = settingsWindow.screen ?? NSScreen.main else { return }
        fitWindow(to: screen)
    }

    private func fitWindow(to screen: NSScreen) {
        let safe = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        guard safe.width > 0, safe.height > 0 else { return }
        var frame = settingsWindow.frame
        let titleHeight = frame.height - settingsWindow.contentRect(forFrameRect: frame).height
        settingsWindow.contentMinSize = NSSize(width: min(310, safe.width),
                                               height: min(235, max(1, safe.height - titleHeight)))
        frame.size.width = min(frame.width, safe.width)
        frame.size.height = min(frame.height, safe.height)
        if !hasPositionedWindow || !safe.intersects(frame) {
            frame.origin.x = safe.maxX - frame.width
            frame.origin.y = safe.maxY - frame.height
        } else {
            frame.origin.x = min(max(frame.minX, safe.minX), safe.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, safe.minY), safe.maxY - frame.height)
        }
        hasPositionedWindow = true
        if frame != settingsWindow.frame {
            settingsWindow.setFrame(frame, display: true)
        }
    }
}

private struct SharkControls: View {
    @ObservedObject var settings: SchoolSettings
    let thumbnails: [SharkSpecies: CGImage]
    private let accent = Color(red: 0.10, green: 0.64, blue: 0.66)
    @State private var sizeSpecies: SharkSpecies?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                controls
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible, axes: .vertical)
            Divider()
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 15) {
            viewPicker
            VStack(alignment: .leading, spacing: 8) {
                schoolHeader
                VStack(spacing: 3) {
                    ForEach(SharkSpecies.allCases) { species in
                        speciesRow(species)
                    }
                }
            }
            Button {
                settings.addRandom()
            } label: {
                Label("随机添加", systemImage: "shuffle")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .disabled(atCapacity)
            .help(atCapacity ? "每个桌面最多显示 \(SchoolConfiguration.capacity) 条鲨鱼" : "从四种鲨鱼中随机添加一条")

            Divider()
            sizeControls
            Toggle("鼠标靠近时避让", isOn: Binding(
                get: { settings.configuration.reactsToCursor },
                set: { settings.setCursorAvoidance($0) }
            ))
            .toggleStyle(.switch)
            .font(.system(size: 14))
            wallpaperControls
        }
    }

    private var wallpaperControls: some View {
        let status = settings.wallpaperSamplingStatus
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("壁纸取色")
                Spacer()
                Text(status?.title ?? (settings.configuration.total == 0 ? "添加鲨鱼后取色" : "等待桌面显示"))
                    .foregroundStyle(.secondary)
            }
            if status == .permissionRequired {
                Button {
                    RenderedWallpaper.requestAccess()
                } label: {
                    Label("启用动态壁纸取色", systemImage: "eyedropper")
                }
                .buttonStyle(.bordered)
                .help("macOS 要求授权屏幕录制。应用只读取系统壁纸层。")
            }
        }
        .font(.system(size: 13))
    }

    private var footer: some View {
        VStack(spacing: 10) {
            PerformanceReadout(metrics: settings.animationMetrics, isPaused: settings.isPaused)
            HStack {
                Button {
                    settings.isPaused.toggle()
                } label: {
                    Label(settings.isPaused ? "继续游动" : "暂停游动",
                          systemImage: settings.isPaused ? "play.fill" : "pause.fill")
                }
                Spacer()
                Button("退出鲨鱼") { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
            .buttonStyle(.bordered)
            .font(.system(size: 13))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var atCapacity: Bool {
        settings.configuration.total >= SchoolConfiguration.capacity
    }

    private var schoolHeader: some View {
        HStack {
            Text("鱼群")
                .font(.system(size: 15, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text("\(settings.configuration.total) 条")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel("共 \(settings.configuration.total) 条鲨鱼")
        }
    }

    private var viewPicker: some View {
        HStack(spacing: 12) {
            Text("观察视角")
                .font(.system(size: 14, weight: .medium))
            Spacer()
            Picker("观察视角", selection: Binding(
                get: { settings.configuration.viewpoint },
                set: { settings.setViewpoint($0) }
            )) {
                ForEach(SharkViewpoint.allCases) { viewpoint in
                    Text(viewpoint.title).tag(viewpoint)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("观察视角")
        }
    }

    private var sizeControls: some View {
        let limits = SchoolConfiguration.sizeRange
        let size = settings.configuration.sizePercent(for: sizeSpecies)
        let mixed = sizeSpecies == nil && settings.configuration.mixedSizes
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("鲨鱼大小")
                    .font(.system(size: 14, weight: .medium))
                Picker("调整范围", selection: $sizeSpecies) {
                    Text("全部品种").tag(nil as SharkSpecies?)
                    ForEach(SharkSpecies.allCases) { species in
                        Text(species.title).tag(Optional(species))
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(width: 112)
                Spacer()
                Text(mixed ? "混合" : "\(size)%")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { Double(settings.configuration.sizePercent(for: sizeSpecies)) },
                set: { settings.setSize(Int($0.rounded()), for: sizeSpecies) }
            ), in: Double(limits.lowerBound)...Double(limits.upperBound), step: 1)
            .tint(accent)
            .accessibilityLabel(sizeSpecies.map { "\($0.title)大小" } ?? "全部鲨鱼大小")
            .accessibilityValue(mixed ? "混合" : "\(size)%")
        }
    }

    private func speciesRow(_ species: SharkSpecies) -> some View {
        let count = settings.configuration[species]
        return HStack(spacing: 7) {
            if let thumbnail = thumbnails[species] {
                Image(decorative: thumbnail, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 53, height: 27)
                    .accessibilityHidden(true)
            }
            Text(species.title)
                .font(.system(size: 14, weight: species == .hammerhead ? .semibold : .regular))
            Spacer()
            Button {
                settings.remove(species)
            } label: {
                Image(systemName: "minus").stepIcon()
            }
            .buttonStyle(FishStepStyle())
            .disabled(count == 0)
            .accessibilityLabel("减少一条\(species.title)")
            Text(String(count))
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .frame(minWidth: 21)
                .accessibilityLabel("\(species.title) \(count) 条")
            Button {
                settings.add(species)
            } label: {
                Image(systemName: "plus").stepIcon()
            }
            .buttonStyle(FishStepStyle())
            .disabled(atCapacity)
            .accessibilityLabel("增加一条\(species.title)")
        }
        .padding(.horizontal, 6)
        .frame(height: 35)
        .background(
            species == .hammerhead ? accent.opacity(0.075) : .clear,
            in: RoundedRectangle(cornerRadius: 7)
        )
    }
}

private struct PerformanceReadout: View {
    @ObservedObject var metrics: AnimationMetrics
    let isPaused: Bool

    var body: some View {
        let status = metrics.status
        let state = isPaused ? "已暂停" : status?.framesPerSecond.map({ "动画 \($0) FPS" }) ?? "等待桌面显示"
        HStack(spacing: 4) {
            Image(systemName: "speedometer")
                .accessibilityHidden(true)
            Text(state)
                .monospacedDigit()
            Spacer()
            if let status {
                Text("屏幕 \(status.refreshRate) Hz")
                    .monospacedDigit()
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .help("动画帧率取最近约一秒内提交的画面数")
    }
}

private extension Image {
    func stepIcon() -> some View {
        self.font(.system(size: 11, weight: .semibold))
            .frame(width: 30, height: 28)
            .contentShape(Rectangle())
    }
}

private struct FishStepStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Color.primary.opacity(configuration.isPressed ? 0.17 : 0.075),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .opacity(isEnabled ? 1 : 0.36)
    }
}
