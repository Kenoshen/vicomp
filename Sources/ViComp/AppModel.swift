import AppKit
import Combine
import ViCompCore

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case overview, counties, clinicians, clients, sessions, invoices, settings

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .overview: return "house"
        case .counties: return "building.columns"
        case .clinicians: return "stethoscope"
        case .clients: return "person.2"
        case .sessions: return "calendar"
        case .invoices: return "doc.text"
        case .settings: return "gearshape"
        }
    }
}

/// Where the database lives. Only on this Mac: never in iCloud or any shared folder.
enum AppPaths {
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(AppInfo.name, isDirectory: true)
    }

    static var database: URL { supportDirectory.appendingPathComponent("ViComp.sqlite") }

    /// Creates the folder readable only by the current user.
    static func prepare() throws {
        try FileManager.default.createDirectory(
            at: supportDirectory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: supportDirectory.path)
    }

    static func lockDown(_ url: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

enum AppInfo {
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "ViComp"
    }
}

/// Shared app state. Views read the published lists and call `perform` to write;
/// every write reloads the lists so all windows stay current.
@MainActor
final class AppModel: ObservableObject {
    let store: Store

    @Published var section: AppSection = .overview
    /// Set by the File menu: the matching list view opens its "new" form.
    @Published var newRequest: AppSection?
    @Published var errorMessage: String?

    @Published private(set) var counties: [County] = []
    @Published private(set) var clinicians: [Clinician] = []
    @Published private(set) var clients: [Client] = []
    @Published private(set) var sessions: [Session] = []
    @Published private(set) var invoices: [Invoice] = []
    @Published private(set) var settings = ViCompCore.Settings()
    @Published private(set) var summary = Store.Summary()
    /// Bumped on every reload, for views that query the store directly.
    @Published private(set) var revision = 0

    /// Clients offered in pickers: archived ones are left out.
    var activeClients: [Client] { clients.filter { !$0.isArchived } }

    init(store: Store) {
        self.store = store
        reload()
    }

    static func openDefault() throws -> AppModel {
        try AppPaths.prepare()
        let store = try Store(path: AppPaths.database.path)
        AppPaths.lockDown(AppPaths.database)
        return AppModel(store: store)
    }

    func reload() {
        do {
            counties = try store.counties()
            clinicians = try store.clinicians()
            clients = try store.clients()
            sessions = try store.sessions()
            invoices = try store.invoices()
            settings = try store.settings()
            summary = try store.summary()
            revision += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Runs a write, reloads, and reports any error. Returns false on failure.
    @discardableResult
    func perform(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            reload()
            return true
        } catch {
            errorMessage = error.localizedDescription
            reload()
            return false
        }
    }

    func requestNew(_ section: AppSection) {
        self.section = section
        newRequest = section
    }

    // MARK: Backup

    func backUp() {
        let panel = NSSavePanel()
        panel.title = "Back Up ViComp Data"
        panel.message = "Choose where to save a copy of all ViComp data. Keep it somewhere private."
        panel.allowedContentTypes = [.init(filenameExtension: "sqlite")!]
        let stamp = LocalDate.today.description
        panel.nameFieldStringValue = "ViComp Backup \(stamp).sqlite"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try? FileManager.default.removeItem(at: url)
            try store.db.backup(to: url.path)
            AppPaths.lockDown(url)
        } catch {
            errorMessage = "Backup failed: \(error.localizedDescription)"
        }
    }

    func revealDatabase() {
        NSWorkspace.shared.activateFileViewerSelecting([AppPaths.database])
    }
}
