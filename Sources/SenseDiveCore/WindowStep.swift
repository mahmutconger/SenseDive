import Foundation

/// A control of the window in front that Claude can name by its number.
public struct WindowControl: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case button, link, checkbox, option, field = "text field" }
    public let id: Int
    public let kind: Kind
    /// Read from the window, so the user sees what is really pressed and not what Claude says about it.
    public let label: String
    public let value: String

    /// Nil if the user could not recognize the control by its label.
    public init?(id: Int, kind: Kind, label: String, value: String = "") {
        func line(_ text: String, _ limit: Int) -> String {
            String(WindowStep.visible(WindowText.clean(text)).replacing("\n", with: " ").prefix(limit))
        }
        let label = line(label, 120)
        guard label.contains(where: { $0.isLetter || $0.isNumber }), !label.contains(WindowText.removed) else { return nil }
        // The user writes these. Fields that hide their text are left out before this.
        guard kind != .field || !Self.names(label, Self.secret) else { return nil }
        (self.id, self.kind, self.label, self.value) = (id, kind, label, line(value, 200))
    }
    var line: String { "[\(id)] \(kind.rawValue): \(label)" + (value.isEmpty ? "" : " = \(value)") }
    /// The same control, although it can have another number or value by now.
    public func isSame(as other: WindowControl) -> Bool { kind == other.kind && label == other.label }

    private static let secret = [
        "parola", "şifre", "pin", "cvv", "cvc", "kart numara", "kart no", "iban", "doğrulama kod", "güvenlik kod", "tek kullanımlık",
        "password", "passcode", "passphrase", "card number", "verification code", "security code", "one-time", "otp"]
    private static let risky = [
        "gönder", "sil", "kaldır", "öde", "satın", "sipariş", "onayla", "yayınla", "paylaş", "boşalt", "aktar", "havale",
        "iptal", "kaydetme", "değiştir", "çöp", "biçimlendir", "abone", "imzala", "başvur",
        "send", "delete", "remove", "erase", "pay", "buy", "purchase", "order", "checkout", "confirm", "publish", "post",
        "share", "submit", "transfer", "trash", "empty", "discard", "replace", "format", "uninstall", "subscribe",
        "unsubscribe", "cancel", "sign", "apply", "don't save", "don’t save"]
    /// Its label sounds like something that cannot be undone. Not every such control says so.
    public var isRisky: Bool {
        kind != .field && Self.names(label, Self.risky)
    }
    /// Whether a word of the label begins like one of these.
    private static func names(_ label: String, _ words: [String]) -> Bool {
        [label.lowercased(with: Locale(identifier: "tr_TR")), label.lowercased(with: Locale(identifier: "en_US"))].contains { text in
            words.contains { word in
                text.range(of: #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: word), options: .regularExpression) != nil
            }
        }
    }
}

/// One thing that Claude wants to do in the window. Nothing happens before the user agrees.
public enum WindowStep: Equatable, Sendable {
    case press(Int)
    case write(Int, text: String, replaces: Bool)

    public static let textLimit = 2_000
    /// For one question.
    public static let limit = 10
    public var control: Int {
        switch self {
        case .press(let id), .write(let id, _, _): id
        }
    }
    /// Nil if the call does not follow the definition of its tool.
    public init?(_ call: ToolCall) {
        guard let id = call.input["control"]?.whole else { return nil }
        switch call.name {
        case "press": self = .press(id)
        case "write":
            guard let text = call.input["text"]?.text, let replaces = call.input["replace"]?.flag else { return nil }
            // The user must be able to see everything that is written.
            let visible = Self.visible(text)
            guard visible.count <= Self.textLimit, replaces || !visible.isEmpty else { return nil }
            self = .write(id, text: visible, replaces: replaces)
        default: return nil
        }
    }
    /// Without characters that nobody sees, or that change the direction of the others.
    static func visible(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || $0 == "\u{200D}" || ![.control, .format, .privateUse].contains($0.properties.generalCategory)
        }))
    }
    /// A field cannot be pressed, and only a field can be written in.
    public func fits(_ control: WindowControl) -> Bool {
        if case .press = self { control.kind != .field } else { control.kind == .field }
    }

    static let tools: JSONValue = [
        ["name": "press",
         "description": "Presses a button or link, or changes a checkbox or option, of the window in front. The user must agree first. The result shows the window afterwards, in which every control has a new number.",
         "input_schema": ["type": "object",
                          "properties": ["control": ["type": "integer", "description": "The number of the control in the newest list of controls"]],
                          "required": ["control"]]],
        ["name": "write",
         "description": "Writes in a text field of the window in front. It does not press Return and sends nothing. The user must agree first. The result shows the window afterwards, in which every control has a new number.",
         "input_schema": ["type": "object",
                          "properties": [
                            "control": ["type": "integer", "description": "The number of the text field in the newest list of controls"],
                            "text": ["type": "string", "description": "What to write, at most 2000 characters"],
                            "replace": ["type": "boolean", "description": "True to replace everything in the field. False to insert the text at the cursor and keep the rest."]],
                          "required": ["control", "text", "replace"]]]
    ]
}

/// A tool that Claude wants to use.
public struct ToolCall: Equatable, Sendable {
    public let id: String
    public let name: String
    public let input: JSONValue
    init?(_ block: JSONValue) {
        guard block["type"] == "tool_use", let id = block["id"]?.text, let name = block["name"]?.text, let input = block["input"] else { return nil }
        (self.id, self.name, self.input) = (id, name, input)
    }
}

/// What a control says about itself.
public struct ControlDetails {
    public var kind: WindowControl.Kind
    public var label: String
    public var value: String
    public init(kind: WindowControl.Kind, label: String, value: String = "") { (self.kind, self.label, self.value) = (kind, label, value) }
}
public protocol ActionableElement: WindowElement {
    /// Nil if it cannot be used right now, or if it is not a control.
    func control(_ details: WindowDetails<Self>) -> ControlDetails?
}
/// Finds the controls of a window in reading order.
public struct ControlReader<Element: ActionableElement> {
    private static var limit: Int { 120 }
    private let deadline: ContinuousClock.Instant
    private var next: Int
    private var elements = 0
    private var found: [(control: WindowControl, element: Element)] = []

    /// Numbers go on from `first`, so one from an older list never means another control.
    public static func read(_ window: Element, from first: Int, until deadline: ContinuousClock.Instant) -> [(control: WindowControl, element: Element)] {
        var reader = ControlReader(deadline: deadline, next: first)
        reader.visit(window, depth: 0)
        return reader.found
    }
    private init(deadline: ContinuousClock.Instant, next: Int) { (self.deadline, self.next) = (deadline, next) }

    private mutating func visit(_ element: Element, depth: Int) {
        elements += 1
        guard depth < 200, elements <= 8_000, found.count < Self.limit, ContinuousClock.now < deadline else { return }
        let details = element.details()
        // Not even its place is passed on.
        guard !details.isPassword, !["AXMenuBar", "AXMenu", "AXScrollBar"].contains(details.role) else { return }
        if let its = element.control(details), let control = WindowControl(id: next, kind: its.kind, label: its.label, value: its.value) {
            found.append((control, element))
            next += 1
            return
        }
        for child in details.children { visit(child, depth: depth + 1) }
    }
}
