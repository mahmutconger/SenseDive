/// Where an answer came from. The answer field is the only source today.
/// Sources only bring text in. Nothing passes an answer from one to another.
public struct ReplySource: Hashable, Sendable {
    public let id: String
    public init(id: String) { self.id = id }

    public static let panel = ReplySource(id: "panel")
}
