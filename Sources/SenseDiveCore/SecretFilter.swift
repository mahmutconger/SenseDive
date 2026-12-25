import Foundation

/// A last line of defense, not a guarantee of secret detection.
/// It looks for a secret next to its label, so explanations about passwords pass.
enum SecretFilter {
    private static let label = #"(?:parola|şifre(?!le|li|siz)|password|passcode|pin kod|api[ _-]?(?:key|anahtar)|access[ _-]?token|gizli anahtar)"#
    private static let code = #"(?:doğrulama kod|güvenlik kod|tek kullanımlık|verification code|\botp\b)"#
    /// Four or more digits, or a longer token that contains a digit.
    private static let value = #"(?:\d(?:[ -]?\d){3,}|(?=[\p{L}\p{N}!@#$%*_.+\-]*\d)[\p{L}\p{N}!@#$%*_.+\-]{6,})"#

    private static let patterns = [
        #"(?i)(?<![a-z0-9])(?:sk-[a-z0-9_-]{10,}|gh[pousr]_[a-z0-9]{12,})"#,
        #"AKIA[A-Z0-9]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
        #"(?i)\bbearer\s+[a-z0-9._~+/=-]{16,}"#,
        // "Parola: x", "Wi-Fi şifren şu: x"
        #"(?i)\#(label)\p{L}{0,6}(?:\s+\p{L}+)?\s*[:=]\s*\S"#,
        // "Şifreniz mavi42kapı"
        #"(?i)\#(label)\p{L}{0,6}(?:\s+\p{L}+){0,2}\s+["'“‘(]?\#(value)"#,
        #"(?i)\#(code)\p{L}{0,6}\s*[:=]\s*\S"#,
        #"(?i)\#(code)\D{0,40}\d(?:[ -]?\d){3,7}"#,
        #"(?i)\d(?:[ -]?\d){3,7}\D{0,40}\#(code)"#,
        // Turkish IBAN
        #"(?i)\btr\d{2}(?:\s?\d{4}){5}\s?\d{2}\b"#,
        // A bare 4 to 8 digit code, unless it reads as a year
        #"^\s*(?!(?:1\d|20)\d{2}\s*$)\d{4,8}\s*$"#
    ]

    static func matches(_ text: String) -> Bool {
        let base = text.precomposedStringWithCanonicalMapping
        // Turkish İ and I do not fold to i and ı without the Turkish locale,
        // while English labels need the default folding.
        let variants = [base, base.lowercased(with: Locale(identifier: "tr_TR")), base.lowercased()]
        return variants.contains { variant in
            patterns.contains { variant.range(of: $0, options: .regularExpression) != nil }
        } || hasCardNumber(base)
    }

    private static func hasCardNumber(_ text: String) -> Bool {
        var rest = text.startIndex..<text.endIndex
        while let run = text.range(of: #"\d+(?:[ -]\d+)*"#, options: .regularExpression, range: rest) {
            let groups = text[run].split { $0 == " " || $0 == "-" }
            for start in groups.indices {
                var digits = ""
                for group in groups[start...] {
                    digits += group
                    if digits.count > 19 { break }
                    if digits.count >= 13, passesLuhn(digits) { return true }
                }
            }
            rest = run.upperBound..<text.endIndex
        }
        return false
    }

    private static func passesLuhn(_ digits: String) -> Bool {
        var sum = 0
        for (index, digit) in digits.reversed().compactMap(\.wholeNumberValue).enumerated() {
            let doubled = digit * 2
            sum += index.isMultiple(of: 2) ? digit : (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum.isMultiple(of: 10)
    }
}
