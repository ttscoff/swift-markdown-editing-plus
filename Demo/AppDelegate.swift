import AppKit

/// SPM launches this as a bare executable, so macOS treats it as a background
/// process unless we opt into a normal app activation policy.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var magicKeyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // Catch F6/F7 and ⌃⌘R / ⌃⌘F before SwiftUI/menu key-equivalent handling.
        // Same entry point as the toolbar buttons.
        magicKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Self.isCommandW(event),
               let window = NSApp.keyWindow,
               DemoSettingsOpener.isSettingsWindow(window) {
                let close = { window.performClose(nil) }
                if Thread.isMainThread {
                    close()
                } else {
                    DispatchQueue.main.async(execute: close)
                }
                return nil
            }
            guard NSApp.keyWindow != nil else { return event }
            guard let action = Self.magicAction(for: event) else { return event }

            let run = {
                switch action {
                case .reference: DemoEditorActions.magicReference()
                case .footnote: DemoEditorActions.magicFootnote()
                }
            }
            if Thread.isMainThread {
                run()
            } else {
                DispatchQueue.main.sync(execute: run)
            }
            return nil
        }

        if NSApp.windows.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.bringWindowsForward()
            }
        } else {
            bringWindowsForward()
        }
    }

    private enum MagicAction {
        case reference
        case footnote
    }

    /// ⌘W with no other modifiers. Settings is not a document window, so the
    /// File → Close command stays disabled while it is key.
    private static func isCommandW(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command),
              !flags.contains(.shift),
              !flags.contains(.option),
              !flags.contains(.control)
        else { return false }
        return (event.charactersIgnoringModifiers ?? "").lowercased() == "w"
    }

    private static func magicAction(for event: NSEvent) -> MagicAction? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = (event.charactersIgnoringModifiers ?? "").lowercased()

        let isF6 = event.specialKey == .f6 || event.keyCode == 97
            || event.charactersIgnoringModifiers?.unicodeScalars.first?.value == UInt32(NSF6FunctionKey)
        let isF7 = event.specialKey == .f7 || event.keyCode == 98
            || event.charactersIgnoringModifiers?.unicodeScalars.first?.value == UInt32(NSF7FunctionKey)
        if isF6 { return .reference }
        if isF7 { return .footnote }

        let chord = flags.contains(.command) && flags.contains(.control)
            && !flags.contains(.option) && !flags.contains(.shift)
        if chord {
            if key == "r" { return .reference }
            if key == "f" { return .footnote }
        }
        return nil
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
