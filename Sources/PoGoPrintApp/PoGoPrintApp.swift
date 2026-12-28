import SwiftUI

@main
struct PoGoPrintApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            PrinterPanel(server: delegate.server, openDebug: delegate.openDebug)
        } label: {
            MenuIcon(server: delegate.server)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let server = PrinterServer()
    private var debugWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        server.start()
        server.refreshAddedToMac()
        server.findKnownPrinter()
    }

    func applicationWillTerminate(_ notification: Notification) { server.stop() }

    /// A real window, because the panel closes as soon as you click elsewhere.
    func openDebug() {
        if debugWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: DebugView(server: server)))
            window.title = "PoGo Print: Debug"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 600, height: 430))
            window.center()
            debugWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        debugWindow?.makeKeyAndOrderFront(nil)
    }
}

private struct MenuIcon: View {
    @ObservedObject var server: PrinterServer

    private var name: String {
        switch server.state {
        case .printing: return "sending"
        case .failed: return "error"
        default:
            if server.last?.result.isProblem == true { return "error" }
            if server.printingSince != nil { return "sending" }
            return server.testMode ? "test" : "idle"
        }
    }

    var body: some View { Image(nsImage: Self.images[name]!) }

    private static let images = Dictionary(uniqueKeysWithValues: ["idle", "sending", "error", "test"].map { name in
        let image = Bundle.main.image(forResource: "menubar-\(name)") ?? NSImage()
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        image.accessibilityDescription = "PoGo Print"
        return (name, image)
    })
}
