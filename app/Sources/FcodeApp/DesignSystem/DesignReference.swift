import Foundation

enum DesignReferenceKind: String, Codable {
    case html
    case image
}

/// Describes a design reference attached to the project.
/// The path is stored relative to the project root so the project can be moved or shared.
struct DesignReference: Codable, Equatable {
    let kind: DesignReferenceKind
    let relativePath: String
    
    /// The last path component, for UI display.
    var displayName: String {
        return (relativePath as NSString).lastPathComponent
    }
}
