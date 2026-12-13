import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Where a wallpaper provider returns the system placeholder, try its local
/// image file before falling back to the rendered desktop's wallpaper layers.
enum WallpaperImageSelection {
    static func localPhoto(for screen: NSScreen) -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let storeURL = support.appendingPathComponent("com.apple.wallpaper/Store/Index.plist")
        guard let data = try? Data(contentsOf: storeURL), data.count < 4_000_000,
              let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                  as? [String: Any] else { return nil }
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
           let uuidString = CFUUIDCreateString(nil, uuid) as String?,
           let displays = root["Displays"] as? [String: Any],
           let configured = displays[uuidString] as? [String: Any] {
            return photo(in: configured)
        }
        // A per-Space selection can override the shared entry.
        if let spaces = root["Spaces"] as? [String: Any], !spaces.isEmpty { return nil }
        return photo(in: root["AllSpacesAndDisplays"] as? [String: Any])
    }

    private static func photo(in selection: [String: Any]?) -> URL? {
        let desktop = selection?["Desktop"] as? [String: Any] ?? selection?["Linked"] as? [String: Any]
        let content = desktop?["Content"] as? [String: Any]
        guard let choices = content?["Choices"] as? [[String: Any]], choices.count == 1,
              let choice = choices.first, let provider = choice["Provider"] as? String,
              provider == "com.apple.wallpaper.choice.image" || provider == "com.apple.wallpaper.extension.photos"
        else { return nil }

        if let files = choice["Files"] as? [[String: Any]] {
            for file in files {
                if let image = imageURL(file["URL"]) { return image }
            }
        }
        if let data = choice["Configuration"] as? Data,
           let config = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any] {
            return imageURL(config["url"]) ?? imageURL(config["URL"]) ?? imageURL(config["imageURL"])
        }
        return nil
    }

    private static func imageURL(_ value: Any?) -> URL? {
        guard let path = value as? String,
              let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : URL(string: path),
              url.isFileURL, !url.hasDirectoryPath,
              UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
              FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        return url
    }
}

@MainActor
enum RenderedWallpaper {
    static var isSupported: Bool {
        if #available(macOS 14, *) { return true }
        return false
    }

    static var hasAccess: Bool {
        isSupported && CGPreflightScreenCaptureAccess()
    }

    static func requestAccess() {
        guard isSupported, !hasAccess else { return }
        if !CGRequestScreenCaptureAccess(),
           let preferences = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(preferences)
        }
    }

    @available(macOS 14, *)
    static func image(for displayID: CGDirectDisplayID) async -> CGImage? {
        guard hasAccess,
              let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == displayID }),
              display.frame.width > 0, display.frame.height > 0 else { return nil }

        let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
        let wallpaperWindows = content.windows.filter { window in
            let owner = window.owningApplication?.bundleIdentifier
            let systemOwner = owner == nil || owner == "com.apple.dock" || owner == "com.apple.WindowServer"
                || owner?.lowercased().hasPrefix("com.apple.wallpaper") == true
            let portion = window.frame.intersection(display.frame)
            return systemOwner && (desktopLevel - 6...desktopLevel).contains(window.windowLayer)
                && portion.width >= 0.95 * display.frame.width && portion.height >= 0.95 * display.frame.height
        }
        guard !wallpaperWindows.isEmpty else { return nil }

        // An allowlist keeps every app, even windows created during capture,
        // outside the image. The snapshot is used in memory and then released.
        let filter = SCContentFilter(display: display, including: wallpaperWindows)
        if #available(macOS 14.2, *) { filter.includeMenuBar = false }
        let request = SCStreamConfiguration()
        let scale = 480 / max(display.frame.width, display.frame.height)
        request.width = max(1, Int((display.frame.width * scale).rounded()))
        request.height = max(1, Int((display.frame.height * scale).rounded()))
        request.showsCursor = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: request)
    }
}
