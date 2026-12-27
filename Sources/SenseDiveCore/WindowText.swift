import Foundation

/// A part of a window, as macOS describes it to assistive apps.
public protocol WindowElement {
    /// Fetches everything at once, because each request goes to another app.
    func details() -> WindowDetails<Self>
}
public struct WindowDetails<Element> {
    public var role: String
    public var isPassword: Bool
    public var text: String?
    public var children: [Element]
    public init(role: String, isPassword: Bool = false, text: String? = nil, children: [Element] = []) {
        (self.role, self.isPassword, self.text, self.children) = (role, isPassword, text, children)
    }
}

/// The text of the window in front, prepared for one question.
public struct WindowText: Equatable, Sendable {
    public static let limit = 24_000, selectionLimit = 8_000
    /// After a step, because the first text is sent again each time.
    public static let laterLimit = 6_000
    public let app: String
    public let title: String
    public let selection: String
    public let body: String
    /// Empty unless Claude may act in the window.
    public let controls: [WindowControl]
    /// Of the menu that was looked at last.
    public let items: [WindowControl]
    /// Only the beginning was taken.
    public let isCut: Bool

    /// Nil if there is nothing to send.
    public init?(app: String, title: String, selection: String, body: String, controls: [WindowControl] = [], items: [WindowControl] = [], limit: Int = Self.limit) {
        let selected = Self.clean(selection), text = Self.clean(body)
        guard !(selected + text).isEmpty || !(controls + items).isEmpty else { return nil }
        self.app = Self.clean(app)
        self.title = String(Self.clean(title).prefix(300))
        self.selection = String(selected.prefix(Self.selectionLimit))
        self.body = String(text.prefix(limit))
        (self.controls, self.items) = (controls, items)
        isCut = selected.count > Self.selectionLimit || text.count > limit
    }
    public var count: Int { selection.count + body.count + Self.list(controls).count + Self.list(items).count }
    private static func list(_ controls: [WindowControl]) -> String { controls.map(\.line).joined(separator: "\n") }
    public func control(_ id: Int) -> WindowControl? { (controls + items).first { $0.id == id } }

    /// The question comes last, after the text that it is about.
    public func prompt(for question: String) -> String { described + "\n\n" + question }
    /// Everything in it comes from the window.
    public var described: String {
        var parts = ["<window>", "App: \(app)", "Title: \(title)"]
        if !selection.isEmpty { parts.append("<selected_text>\n\(selection)\n</selected_text>") }
        if !body.isEmpty { parts.append("<text>\n\(body)\n</text>") }
        if isCut { parts.append("The text was too long, so only its beginning is here.") }
        if !controls.isEmpty { parts.append("<controls>\n\(Self.list(controls))\n</controls>") }
        if let menu = items.first?.menu { parts.append("<menu>\nItems of the menu \(menu), which is closed again:\n\(Self.list(items))\n</menu>") }
        return (parts + ["</window>"]).joined(separator: "\n")
    }

    static let removed = "[removed]"
    /// Leaves out lines that look like a secret. A window can hold anything, so one line must not stop the question.
    static func clean(_ text: String) -> String {
        var lines: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            // The text cannot end its own section.
            let plain = line.replacing("<", with: "‹").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !plain.isEmpty else { continue }
            let next = SecretFilter.matches(plain) ? removed : plain
            if next != lines.last { lines.append(next) }
        }
        let whole = lines.joined(separator: "\n")
        // A label and its value can be on two lines.
        guard SecretFilter.matches(whole) else { return whole }
        var kept: [String] = []
        for line in lines {
            if let last = kept.last, SecretFilter.matches(last + "\n" + line) {
                kept[kept.count - 1] = removed
            } else {
                kept.append(line)
            }
        }
        let rest = kept.joined(separator: "\n")
        return SecretFilter.matches(rest) ? "" : rest
    }
}

/// Collects the text of a window in reading order.
public struct WindowReader {
    private static let texts: Set = ["AXStaticText", "AXTextArea", "AXTextField", "AXComboBox"]
    private static let inline: Set = ["AXStaticText", "AXLink"]
    /// Controls say little about the content, and a sidebar or toolbar can show other pages.
    private static let skipped: Set = [
        "AXMenuBar", "AXMenu", "AXToolbar", "AXScrollBar", "AXSplitter", "AXButton", "AXMenuButton", "AXPopUpButton",
        "AXRadioButton", "AXCheckBox", "AXSlider", "AXIncrementor", "AXRuler", "AXImage", "AXGrowArea"]
    private let deadline: ContinuousClock.Instant
    private var elements = 0, characters = 0
    private var pages: [String] = []

    private init(_ deadline: ContinuousClock.Instant) { self.deadline = deadline }

    /// A window that shows web pages or messages is read without what is around them.
    public static func read<Element: WindowElement>(_ window: Element, until deadline: ContinuousClock.Instant) -> String {
        var reader = WindowReader(deadline)
        let around = reader.text(of: window, depth: 0, inPage: false).text
        let pages = reader.pages.filter { !$0.isEmpty }
        return pages.isEmpty ? around : pages.joined(separator: "\n")
    }

    private mutating func text<Element: WindowElement>(of element: Element, depth: Int, inPage: Bool) -> (text: String, isInline: Bool) {
        elements += 1
        // Another app may have an endless or very slow window.
        guard depth < 200, elements <= 8_000, characters <= WindowText.limit * 2, ContinuousClock.now < deadline else { return ("", false) }
        let details = element.details()
        guard !details.isPassword, !Self.skipped.contains(details.role) else { return ("", false) }
        // Only a page splits a sentence into pieces. Elsewhere each piece is a label of its own.
        let isPage = inPage || details.role == "AXWebArea"
        let isInline = isPage && Self.inline.contains(details.role)
        if Self.texts.contains(details.role), let own = details.text, !own.isEmpty {
            characters += own.count
            return (own, isInline)
        }
        var result = "", afterInline = false
        for child in details.children {
            let part = text(of: child, depth: depth + 1, inPage: isPage)
            guard !part.text.isEmpty else { continue }
            if details.role == "AXRow" {
                // A row stays on one line, so its cells keep their meaning.
                result += (result.isEmpty ? "" : " | ") + part.text.split(whereSeparator: \.isNewline).joined(separator: " ")
                continue
            }
            if !result.isEmpty {
                let joins = part.text.first?.isPunctuation == true || part.text.first?.isWhitespace == true || result.last?.isWhitespace == true
                result += afterInline && part.isInline ? (joins ? "" : " ") : "\n"
            }
            result += part.text
            afterInline = part.isInline
        }
        if details.role == "AXWebArea" {
            pages.append(result)
            return ("", false)
        }
        return (result, isInline)
    }
}
