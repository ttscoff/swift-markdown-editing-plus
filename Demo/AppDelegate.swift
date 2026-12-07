import AppKit

/// SPM launches this as a bare executable, so macOS treats it as a background
/// process unless we opt into a normal app activation policy.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // Ensure at least one window is visible and frontmost.
        if NSApp.windows.isEmpty {
            // SwiftUI WindowGroup creates asynchronously; retry shortly.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.bringWindowsForward()
            }
        } else {
            bringWindowsForward()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func bringWindowsForward() {
        for window in NSApp.windows {
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}
