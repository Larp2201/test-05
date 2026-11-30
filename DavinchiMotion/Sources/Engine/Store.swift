import Foundation

/// Where projects, imported media and exports live inside the app.
enum Store {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// The single project file used by version 0.2.
    static var legacyProjectURL: URL {
        documents.appendingPathComponent("project.json")
    }

    static var mediaDirectory: URL { folder("Media") }
    static var exportsDirectory: URL { folder("Exports") }
    static var projectsDirectory: URL { folder("Projects") }

    static func media(_ name: String) -> URL {
        mediaDirectory.appendingPathComponent(name)
    }

    static func projectFolder(_ id: UUID) -> URL {
        let url = projectsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func projectFile(_ id: UUID) -> URL {
        projectFolder(id).appendingPathComponent("project.json")
    }

    static func thumbnailFile(_ id: UUID) -> URL {
        projectFolder(id).appendingPathComponent("thumb.jpg")
    }

    private static func folder(_ name: String) -> URL {
        let url = documents.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
