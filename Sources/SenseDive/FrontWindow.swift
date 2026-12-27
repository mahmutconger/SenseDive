import AppKit
import ApplicationServices
import SenseDiveCore

/// Reads another app's window through the accessibility interface of macOS. Only `perform` changes something in it.
enum FrontWindow {
    /// These windows are full of secrets, so they are never read.
    private static let refused: Set = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7",
        "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal"]
    /// These can run commands or change the protection of the Mac, so they are only read.
    private static let onlyRead: Set = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
        "org.alacritty", "com.github.wez.wezterm", "com.apple.systempreferences", "com.apple.ScriptEditor2", "com.apple.Automator",
        "com.apple.shortcuts"]
    /// A slow app must not hold the question back for long.
    private static let patience = Duration.milliseconds(1500)

    /// A window as it was read, with the controls that Claude can use.
    struct Reading: Sendable {
        let text: WindowText
        fileprivate let window: Element
        fileprivate let elements: [Int: Element]
    }
    enum Outcome: Sendable { case done, unclear, changed, elsewhere, failed }

    static var isAllowed: Bool { AXIsProcessTrusted() }
    /// macOS shows how to allow it. Only the user can do that, in System Settings.
    static func askPermission() {
        // The constant is a global variable, which Swift does not consider safe.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
    @MainActor static func canRead(_ app: NSRunningApplication) -> Bool {
        !app.isTerminated && app != .current && !refused.contains(app.bundleIdentifier ?? "")
    }
    @MainActor static func canAct(in app: NSRunningApplication) -> Bool {
        canRead(app) && !onlyRead.contains(app.bundleIdentifier ?? "")
    }
    /// With `first`, the controls are listed too and numbered from there.
    @MainActor static func read(_ app: NSRunningApplication, controlsFrom first: Int? = nil, limit: Int = WindowText.limit) async -> Reading? {
        guard canRead(app) else { return nil }
        let first = canAct(in: app) ? first : nil
        let pid = app.processIdentifier, name = app.localizedName ?? ""
        return await Task.detached(priority: .userInitiated) {
            if let reading = read(pid, name, first, limit) { return reading }
            // Apps built with Electron only describe their window after this. It is their documented switch for such tools.
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, kCFBooleanTrue)
            try? await Task.sleep(for: .milliseconds(600))
            return read(pid, name, first, limit)
        }.value
    }
    private static func read(_ pid: pid_t, _ name: String, _ first: Int?, _ limit: Int) -> Reading? {
        let app = Element(AXUIElementCreateApplication(pid))
        guard let window = app.frontWindow else { return nil }
        let focused = app.element("AXFocusedUIElement")
        let selection = focused.flatMap { $0.isPassword ? nil : $0.string("AXSelectedText") } ?? ""
        let body = WindowReader.read(window, until: .now + patience)
        let controls = first.map { ControlReader.read(window, from: $0, until: .now + patience) } ?? []
        return WindowText(app: name, title: window.string("AXTitle") ?? "", selection: selection,
                          body: body, controls: controls.map(\.control), limit: limit).map {
            Reading(text: $0, window: window, elements: Dictionary(uniqueKeysWithValues: controls.map { ($0.control.id, $0.element) }))
        }
    }

    /// Does one step that the user agreed to. Nothing happens if the window or the control is not the same any more.
    @MainActor static func perform(_ step: WindowStep, in app: NSRunningApplication, _ reading: Reading) async -> Outcome {
        guard canAct(in: app), let element = reading.elements[step.control],
              let control = reading.text.controls.first(where: { $0.id == step.control }), step.fits(control) else { return .changed }
        let pid = app.processIdentifier
        return await Task.detached(priority: .userInitiated) {
            let details = element.details()
            guard let front = Element(AXUIElementCreateApplication(pid)).frontWindow, CFEqual(front.element, reading.window.element) else { return .elsewhere }
            guard !details.isPassword, let now = element.control(details),
                  WindowControl(id: control.id, kind: now.kind, label: now.label)?.isSame(as: control) == true else { return .changed }
            // A button that opens a dialog may only answer once the dialog is closed.
            AXUIElementSetMessagingTimeout(element.element, 2)
            switch step {
            case .press:
                return switch AXUIElementPerformAction(element.element, "AXPress" as CFString) {
                case .success: .done
                case .cannotComplete: .unclear
                default: .failed
                }
            case .write(_, let text, let replaces): return element.write(text, replaces: replaces)
            }
        }.value
    }

    /// Elements belong to another process and do not change here, so any thread can use them.
    fileprivate struct Element: ActionableElement, @unchecked Sendable {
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
        /// Of an app.
        var frontWindow: Element? {
            AXUIElementSetMessagingTimeout(element, 0.5)
            return element("AXFocusedWindow") ?? element("AXMainWindow")
        }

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

        /// Menus are left out, because an open menu holds its app until it closes.
        func control(_ details: WindowDetails<Element>) -> ControlDetails? {
            let kind: WindowControl.Kind
            switch details.role {
            case "AXButton": kind = .button
            case "AXLink": kind = .link
            case "AXCheckBox": kind = .checkbox
            case "AXRadioButton": kind = .option
            case "AXTextField", "AXTextArea", "AXComboBox": kind = .field
            default: return nil
            }
            guard value("AXEnabled") as? Bool != false else { return nil }
            guard kind != .field else {
                guard canSet("AXValue") else { return nil }
                let label = named(["AXTitle", "AXDescription"]) ?? element("AXTitleUIElement")?.named(["AXValue", "AXTitle"])
                    ?? named(["AXPlaceholderValue", "AXHelp"]) ?? String(localized: "Adsız metin alanı")
                return ControlDetails(kind: kind, label: label, value: details.text ?? "")
            }
            // The user closes and hides windows.
            guard !["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"].contains(string("AXSubrole")), canPress else { return nil }
            let label = named(["AXTitle", "AXDescription"]) ?? Self.words(details.children, depth: 0) ?? named(["AXHelp"]) ?? ""
            let state = [.checkbox, .option].contains(kind) ? (value("AXValue") as? Int).map { $0 == 0 ? "off" : "on" } : nil
            return ControlDetails(kind: kind, label: label, value: state ?? "")
        }
        private func named(_ names: [String]) -> String? {
            names.lazy.compactMap(string).first { $0.contains { !$0.isWhitespace } }
        }
        /// A link often has no name of its own, but holds a text or a picture that has one.
        private static func words(_ children: [Element], depth: Int) -> String? {
            guard depth < 4 else { return nil }
            let parts = children.prefix(8).compactMap { $0.named(["AXValue", "AXTitle", "AXDescription"]) ?? words($0.details().children, depth: depth + 1) }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
        private var canPress: Bool {
            var names: CFArray?
            return AXUIElementCopyActionNames(element, &names) == .success && (names as? [String])?.contains("AXPress") == true
        }
        private func canSet(_ name: String) -> Bool {
            var can = DarwinBoolean(false)
            return AXUIElementIsAttributeSettable(element, name as CFString, &can) == .success && can.boolValue
        }
        func write(_ text: String, replaces: Bool) -> Outcome {
            let isFocused = value("AXFocused") as? Bool == true
            if !isFocused { AXUIElementSetAttributeValue(element, "AXFocused" as CFString, kCFBooleanTrue) }
            if !replaces, !isFocused, let length = value("AXNumberOfCharacters") as? Int {
                // Going into a field can select all of it, and that text would be lost.
                var end = CFRange(location: length, length: 0)
                if let end = AXValueCreate(.cfRange, &end) { AXUIElementSetAttributeValue(element, "AXSelectedTextRange" as CFString, end) }
            }
            let result = AXUIElementSetAttributeValue(element, (replaces ? "AXValue" : "AXSelectedText") as CFString, text as CFString)
            guard result == .success || result == .cannotComplete else { return .failed }
            // Some apps accept a text without taking it over.
            let now = string("AXValue") ?? ""
            return (replaces ? now == text : now.contains(text)) ? .done : .unclear
        }
    }
}
