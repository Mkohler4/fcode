import Foundation

struct DesignSystemStore {
    private static let designSystemFileName = "design-system.json"
    private static let designDirectoryName = "design"
    private static let fcodeDirectoryName = ".fcode"
    private static let referenceKeyPrefix = "designSystem.reference."

    static func loadDesignSystem(projectRoot: URL) -> DesignSystem? {
        let designSystemURL = projectRoot
            .appendingPathComponent(fcodeDirectoryName)
            .appendingPathComponent(designSystemFileName)
        guard FileManager.default.fileExists(atPath: designSystemURL.path) else {
            return nil
        }
        do {
            let data = try Data(contentsOf: designSystemURL)
            let decoder = JSONDecoder()
            return try decoder.decode(DesignSystem.self, from: data)
        } catch {
            return nil
        }
    }

    static func saveDesignSystem(_ designSystem: DesignSystem, projectRoot: URL) {
        let fcodeURL = projectRoot.appendingPathComponent(fcodeDirectoryName)
        let designSystemURL = fcodeURL.appendingPathComponent(designSystemFileName)
        do {
            try FileManager.default.createDirectory(at: fcodeURL, withIntermediateDirectories: true, attributes: nil)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(designSystem)
            try data.write(to: designSystemURL, options: .atomic)
        } catch {
            // Handle error as needed
        }
    }

    static func attachReference(from referenceURL: URL, projectRoot: URL) {
        let designDir = projectRoot
            .appendingPathComponent(fcodeDirectoryName)
            .appendingPathComponent(designDirectoryName)
        do {
            try FileManager.default.createDirectory(at: designDir, withIntermediateDirectories: true, attributes: nil)
            let destURL = designDir.appendingPathComponent(referenceURL.lastPathComponent)
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: referenceURL, to: destURL)
            setReference(referenceURL.lastPathComponent, projectRoot: projectRoot)
        } catch {
            // Handle error as needed
        }
    }

    static func reference(projectRoot: URL) -> String? {
        let key = referenceKey(for: projectRoot)
        return UserDefaults.standard.string(forKey: key)
    }

    static func setReference(_ reference: String, projectRoot: URL) {
        let key = referenceKey(for: projectRoot)
        UserDefaults.standard.set(reference, forKey: key)
    }

    private static func referenceKey(for projectRoot: URL) -> String {
        // Mirror taskFileKey(for:) logic: use absolute path
        return referenceKeyPrefix + projectRoot.path
    }
}
