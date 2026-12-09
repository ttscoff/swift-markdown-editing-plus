import Foundation

extension NSString {
    /// Unicode scalar for the single UTF-16 unit at `index`.
    ///
    /// `character(at:)` returns a code unit, not a scalar. Emoji and other
    /// non-BMP characters are surrogate pairs, and `UnicodeScalar` is nil for
    /// those units. Callers treat nil as "not the BMP character I am testing."
    func unicodeScalar(at index: Int) -> UnicodeScalar? {
        guard index >= 0, index < length else { return nil }
        return UnicodeScalar(character(at: index))
    }

    /// `Character` for one UTF-16 unit, or nil when that unit is a surrogate.
    func character(atUTF16Offset index: Int) -> Character? {
        unicodeScalar(at: index).map(Character.init)
    }
}
