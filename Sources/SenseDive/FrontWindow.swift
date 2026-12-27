import AppKit
import ApplicationServices
import SenseDiveCore

/// Reads the text of another app's window through the accessibility interface of macOS. It changes nothing in the window.
enum FrontWindow {
    /// These windows are full of secrets, so they are never read.
    private static let refused: Set = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7",
        "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal"]
    /// A slow app must not hold the question back for long.
    private static let patience = Duration.milliseconds(1500)

    static var isAllowed: Bool { AXIsProcessTrusted() }
    /// macOS shows how to allow it. Only the user can do that, in System Settings.
    static func askPermission() {
        // The constant is a global variable, which Swift does not consider safe.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
    @MainActor static func canRead(_ app: NSRunningApplication) -> Bool {
        !app.isTerminated && app != .current && !refused.contains(app.bundleIdentifier ?? "")
    }
    @MainActor static func read(_ app: NSRunningApplication) async -> WindowText? {
        guard canRead(app) else { return nil }
        let pid = app.processIdentifier, name = app.localizedName ?? ""
        return await Task.detached(priority: .userInitiated) {
            if let text = read(pid, name) { return text }
            // Apps built with Electron only describe their window after this. It is their documented switch for such tools.
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, kCFBooleanTrue)
            try? await Task.sleep(for: .milliseconds(600))
            return read(pid, name)
        }.value
    }
    private static func read(_ pid: pid_t, _ name: String) -> WindowText? {
        let app = Element(AXUIElementCreateApplication(pid))
        AXUIElementSetMessagingTimeout(app.element, 0.5)
        guard let window = app.element("AXFocusedWindow") ?? app.element("AXMainWindow") else { return nil }
        let focused = app.element("AXFocusedUIElement")
        let selection = focused.flatMap { $0.isPassword ? nil : $0.string("AXSelectedText") } ?? ""
        return WindowText(app: name, title: window.string("AXTitle") ?? "", selection: selection,
                          body: WindowReader.read(window, until: .now + patience))
    }

    private struct Element: WindowElement {
        let element: AXUIElement
        init(_ element: AXUIElement) { self.element = element }

        private func value(_ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
        func string(_ name: String) -> String? { value(name) as? String }
        func element(_ name: String) -> Element? { value(name).flatMap(Self.element) }
        private static func element(_ value: CFTypeRef) -> Element? {
            CFGetTypeID(value) == AXUIElementGetTypeID() ? Element(value as! AXUIElement) : nil
        }
        var isPassword: Bool { string("AXSubrole") == "AXSecureTextField" }

        func details() -> WindowDetails<Element> {
            let names = ["AXRole", "AXSubrole", "AXChildren", "AXVisibleRows", "AXNumberOfCharacters"]
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &values) == .success,
                  let found = values as? [CFTypeRef], found.count == names.count else { return WindowDetails(role: "") }
            let role = found[0] as? String ?? ""
            // The text of a password field is not even asked for.
            guard found[1] as? String != "AXSecureTextField" else { return WindowDetails(role: role, isPassword: true) }
            // A long list only gives what is on screen.
            let children = (found[3] as? [CFTypeRef]) ?? (found[2] as? [CFTypeRef]) ?? []
            return WindowDetails(role: role, text: text(role, length: found[4] as? Int ?? 0), children: children.compactMap(Self.element))
        }
        private func text(_ role: String, length: Int) -> String? {
            guard ["AXStaticText", "AXTextArea", "AXTextField", "AXComboBox"].contains(role) else { return nil }
            // A long document gives what is on screen, as the user means that part.
            if length > WindowText.limit, let range = value("AXVisibleCharacterRange") {
                var part: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(element, "AXStringForRange" as CFString, range, &part) == .success,
                   let part = part as? String { return part }
            }
            return string("AXValue")
        }
    }
}
