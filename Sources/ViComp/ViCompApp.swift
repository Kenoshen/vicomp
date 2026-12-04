import AppKit
import SwiftUI
import ViCompCore

@main
struct ViCompApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model: AppModel
    @StateObject private var updater = Updater()

    init() {
        do {
            let model = try AppModel.openDefault()
            _model = StateObject(wrappedValue: model)
        } catch {
            let alert = NSAlert()
            alert.messageText = "ViComp can't open its database"
            alert.informativeText = "\(error.localizedDescription)\n\n\(AppPaths.database.path)"
            alert.runModal()
            exit(1)
        }
    }

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 560)
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheck)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { model.section = .settings }
                    .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("New Session") { model.requestNew(.sessions) }
                    .keyboardShortcut("n")
                Button("New Client") { model.requestNew(.clients) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("New Invoice…") { model.requestNew(.invoices) }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                Divider()
                Button("New Clinician") { model.requestNew(.clinicians) }
                Button("New County") { model.requestNew(.counties) }
            }
            CommandGroup(replacing: .importExport) {
                Button("Back Up Data…") { model.backUp() }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                Button("Show Data in Finder") { model.revealDatabase() }
            }
            CommandGroup(after: .sidebar) {
                ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                    Button(section.title) { model.section = section }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                }
                Divider()
            }
        }

        WindowGroup("Invoice", id: "invoice", for: Int64.self) { $invoiceID in
            if let invoiceID {
                InvoiceDetailView(invoiceID: invoiceID)
                    .environmentObject(model)
                    .frame(minWidth: 720, minHeight: 520)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
