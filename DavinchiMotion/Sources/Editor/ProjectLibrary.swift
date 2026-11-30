import Foundation
import UIKit

struct ProjectInfo: Identifiable, Equatable {
    let id: UUID
    var name: String
    var modified: Date
    var duration: Double
    var width: Double
    var height: Double
    var layerCount: Int

    var aspectLabel: String {
        for preset in AspectPreset.allCases where preset.size.0 == width && preset.size.1 == height {
            return preset.label
        }
        return "\(Int(width))×\(Int(height))"
    }
}

/// Every project lives in Documents/Projects/<id>/ with a project.json and a thumbnail.
final class ProjectLibrary: ObservableObject {
    @Published private(set) var projects: [ProjectInfo] = []

    init() {
        ProjectLibrary.migrateLegacyProject()
        reload()
    }

    func reload() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: Store.projectsDirectory, includingPropertiesForKeys: nil)) ?? []
        var list: [ProjectInfo] = []
        for folder in folders {
            guard let id = UUID(uuidString: folder.lastPathComponent) else { continue }
            let file = folder.appendingPathComponent("project.json")
            guard let data = try? Data(contentsOf: file),
                  let project = try? JSONDecoder().decode(Project.self, from: data) else { continue }
            let attributes = try? fm.attributesOfItem(atPath: file.path)
            let modified = (attributes?[.modificationDate] as? Date) ?? Date.distantPast
            list.append(ProjectInfo(
                id: id,
                name: project.name,
                modified: modified,
                duration: project.duration,
                width: project.width,
                height: project.height,
                layerCount: project.layers.count))
        }
        projects = list.sorted { $0.modified > $1.modified }
    }

    static func load(_ id: UUID) -> Project? {
        guard let data = try? Data(contentsOf: Store.projectFile(id)),
              var project = try? JSONDecoder().decode(Project.self, from: data) else { return nil }
        project.id = id
        return project
    }

    static func save(_ project: Project) {
        guard let data = try? JSONEncoder().encode(project) else { return }
        try? data.write(to: Store.projectFile(project.id), options: .atomic)
    }

    static func thumbnail(_ id: UUID) -> UIImage? {
        let url = Store.projectsDirectory
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent("thumb.jpg")
        return UIImage(contentsOfFile: url.path)
    }

    @discardableResult
    func create(name: String, settings: CanvasSettings) -> UUID {
        var project = Project()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        project.name = trimmed.isEmpty ? "Untitled \(projects.count + 1)" : trimmed
        project.width = settings.width
        project.height = settings.height
        project.fps = settings.fps
        project.background = settings.background
        project.backgroundImage = settings.backgroundImage
        ProjectLibrary.save(project)
        reload()
        return project.id
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var project = ProjectLibrary.load(id) else { return }
        project.name = trimmed
        ProjectLibrary.save(project)
        reload()
    }

    func duplicate(_ id: UUID) {
        guard var project = ProjectLibrary.load(id) else { return }
        let newID = UUID()
        project.id = newID
        project.name += " copy"
        ProjectLibrary.save(project)
        let oldThumb = Store.projectsDirectory
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent("thumb.jpg")
        try? FileManager.default.copyItem(at: oldThumb, to: Store.thumbnailFile(newID))
        reload()
    }

    func delete(_ id: UUID) {
        let folder = Store.projectsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        reload()
    }

    /// Version 0.2 kept one project in Documents/project.json. Move it into the library.
    private static func migrateLegacyProject() {
        let legacy = Store.legacyProjectURL
        guard FileManager.default.fileExists(atPath: legacy.path) else { return }
        if let data = try? Data(contentsOf: legacy),
           var project = try? JSONDecoder().decode(Project.self, from: data) {
            project.id = UUID()
            project.name = "My first project"
            save(project)
        }
        let backup = Store.documents.appendingPathComponent("project-v0.2-backup.json")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: legacy, to: backup)
    }
}
