import SwiftUI

private struct OpenProject: Identifiable {
    let id: UUID
}

/// The start screen: every project as a card, plus New Project.
struct HomeView: View {
    @StateObject private var library = ProjectLibrary()
    @State private var showingNew = false
    @State private var pendingOpen: UUID?
    @State private var openProject: OpenProject?
    @State private var renaming: ProjectInfo?
    @State private var renameText = ""
    @State private var deleting: ProjectInfo?
    @State private var showingSettings = false
    @ObservedObject private var appSettings = AppSettings.shared

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                Button {
                    showingNew = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .bold))
                        Text("New project")
                            .font(.title3.bold())
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 64)
                    .foregroundColor(.black)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.accent))
                }
                .buttonStyle(PressableStyle())

                if library.projects.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "film.stack")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary)
                        Text("No projects yet")
                            .font(.headline)
                        Text("Tap New project to start editing.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else {
                    Text("Your projects")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(library.projects) { info in
                            ProjectCard(info: info)
                                .onTapGesture { openProject = OpenProject(id: info.id) }
                                .contextMenu { cardMenu(info) }
                                .overlay(alignment: .topTrailing) {
                                    Menu { cardMenu(info) } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundColor(.white)
                                            .frame(width: 32, height: 32)
                                            .background(Circle().fill(Color.black.opacity(0.55)))
                                            .padding(8)
                                    }
                                }
                        }
                    }
                }
            }
            .padding(20)
        }
        .id(appSettings.look.rawValue + appSettings.accent.rawValue)
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $showingNew, onDismiss: {
            if let id = pendingOpen {
                pendingOpen = nil
                openProject = OpenProject(id: id)
            }
        }) {
            NewProjectSheet { name, settings in
                pendingOpen = library.create(name: name, settings: settings)
                showingNew = false
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .fullScreenCover(item: $openProject) { item in
            EditorView(projectID: item.id) {
                library.reload()
            }
        }
        .alert("Rename project", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let info = renaming { library.rename(info.id, to: renameText) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog(
            "Delete \(deleting?.name ?? "project")?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let info = deleting { library.delete(info.id) }
                deleting = nil
            }
        } message: {
            Text("This can't be undone.")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Davinchi Motion")
                    .font(.largeTitle.bold())
                Text(library.projects.count == 1 ? "1 project" : "\(library.projects.count) projects")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button { showingSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 20))
                    .foregroundColor(Theme.text)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.raised))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private func cardMenu(_ info: ProjectInfo) -> some View {
        Button {
            renameText = info.name
            renaming = info
        } label: {
            Label("Rename", systemImage: "pencil")
        }
        Button {
            library.duplicate(info.id)
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        Button(role: .destructive) {
            deleting = info
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

struct ProjectCard: View {
    let info: ProjectInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.raised)
                if let thumb = ProjectLibrary.thumbnail(info.id) {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "film")
                        .font(.system(size: 30))
                        .foregroundColor(.secondary)
                }
            }
            .frame(height: 190)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .id(info.modified)

            Text(info.name)
                .font(.subheadline.bold())
                .lineLimit(1)
            Text("\(Timecode.short(info.duration)) · \(info.aspectLabel) · \(info.layerCount) layers")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

struct NewProjectSheet: View {
    let onCreate: (String, CanvasSettings) -> Void
    @State private var name = ""
    @State private var settings = AppSettings.shared.newProjectSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Name").font(.headline)
                        TextField("Untitled", text: $name)
                            .font(.title3)
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
                    }
                    CanvasSettingsForm(settings: $settings)
                }
                .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("New project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(name, settings)
                    }
                    .font(.headline)
                }
            }
        }
    }
}
