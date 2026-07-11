import Foundation

/// A generic design token representing a named value.
///
/// Both `name` and `value` are strings so that tokens can represent CSS-ish values
/// (e.g., "#FF0000", "16px", "1.5rem", "0 2px 4px rgba(0,0,0,0.1)") that the developer can edit directly.
/// The generator will quote these verbatim in the output code or stylesheets.
struct DesignToken: Codable, Equatable {
    var name: String
    var value: String
}

/// A collection of editable design tokens for a design system.
///
/// All tokens are stored as strings to allow round-tripping of CSS-ish values
/// that developers can edit directly. This enables the generator to output
/// these values verbatim in the target language or stylesheet.
struct DesignSystem: Codable, Equatable {
    var colors: [DesignToken]
    var fonts: [DesignToken]
    var spacing: [DesignToken]
    var radii: [DesignToken]
    var shadows: [DesignToken]

    /// An empty design system (no tokens extracted yet).
    static let empty = DesignSystem(colors: [], fonts: [], spacing: [], radii: [], shadows: [])

    /// Returns true if all token arrays are empty.
    var isEmpty: Bool {
        return colors.isEmpty && fonts.isEmpty && spacing.isEmpty && radii.isEmpty && shadows.isEmpty
    }
}
