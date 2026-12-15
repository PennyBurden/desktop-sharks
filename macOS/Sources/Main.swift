import AppKit

@main
struct DesktopSharksApplication {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = ApplicationDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}

@MainActor
private final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private var aquarium: DesktopAquarium?
    private var menu: SharkMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = SchoolSettings()
        let artwork = SharkArtwork()
        aquarium = DesktopAquarium(settings: settings, artwork: artwork)
        menu = SharkMenu(settings: settings, artwork: artwork)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        menu?.openSettings()
        return false
    }
}
