extension String {
    /// True for a Return that arrives as text, as accessibility clients send it.
    /// Line breaks inside a longer text do not count.
    public var isLoneReturn: Bool { self == "\n" || self == "\r" || self == "\r\n" }
}
