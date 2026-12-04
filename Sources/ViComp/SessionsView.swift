import SwiftUI
import ViCompCore

struct SessionsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var selection: Session.ID?
    @State private var editing: Session?
    @State private var deleting: Session?
    @State private var query = ""
    @State private var uninvoicedOnly = false

    private var rows: [Session] {
        model.sessions.filter {
            (!uninvoicedOnly || (!$0.isLocked && !$0.wontBill))
                && matches(query, $0.clientName, $0.cptCode, $0.notes, $0.invoiceNumber)
        }
    }

    var body: some View {
        Group {
            if model.sessions.isEmpty {
                EmptyState(text: model.activeClients.isEmpty ? "Add a client first, then record their sessions." : "No sessions yet.",
                           action: model.activeClients.isEmpty ? "Go to Clients" : "New Session") {
                    if model.activeClients.isEmpty { model.section = .clients } else { startNew() }
                }
            } else {
                Table(rows, selection: $selection) {
                    TableColumn("Date") { Text($0.date.description).monospacedDigit() }
                        .width(min: 80, ideal: 90)
                    TableColumn("Client", value: \.clientName)
                    TableColumn("CPT", value: \.cptCode).width(60)
                    TableColumn("Minutes") { Text("\($0.durationMinutes)").monospacedDigit() }.width(60)
                    TableColumn("Amount") { Text(Money.format($0.amountCents)).monospacedDigit() }
                        .width(min: 70, ideal: 90)
                    TableColumn("Invoice") { s in
                        if s.isLocked {
                            Label(s.invoiceNumber, systemImage: "lock.fill").labelStyle(.titleAndIcon)
                        } else if s.wontBill {
                            Label("Won't bill", systemImage: "nosign").labelStyle(.titleAndIcon)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Not invoiced").foregroundStyle(.secondary)
                        }
                    }
                    TableColumn("Notes", value: \.notes)
                }
                .contextMenu(forSelectionType: Session.ID.self) { ids in
                    if let s = find(ids) {
                        if let invoiceID = s.invoiceID {
                            Button("Open Invoice") { openWindow(id: "invoice", value: invoiceID) }
                        } else {
                            Button("Edit…") { editing = s }
                            Button(s.wontBill ? "Mark as Billable" : "Mark as Won't Bill") {
                                model.perform { try model.store.setWontBill(!s.wontBill, sessionID: s.id) }
                            }
                            Divider()
                            Button("Delete…") { deleting = s }
                        }
                    }
                } primaryAction: { ids in
                    guard let s = find(ids) else { return }
                    if let invoiceID = s.invoiceID { openWindow(id: "invoice", value: invoiceID) } else { editing = s }
                }
                .onDeleteCommand {
                    if let s = selection.flatMap({ find([$0]) }), !s.isLocked { deleting = s }
                }
            }
        }
        .searchable(text: $query)
        .toolbar {
            Toggle(isOn: $uninvoicedOnly) {
                Label("Not Invoiced Only", systemImage: "line.3.horizontal.decrease.circle")
            }
            .help("Show only sessions still waiting to be invoiced")
            Button { startNew() } label: { Label("New Session", systemImage: "plus") }
                .disabled(model.activeClients.isEmpty)
        }
        .onNewRequest(.sessions, model: model) { startNew() }
        .sheet(item: $editing) { SessionForm(session: $0) }
        .confirmDelete($deleting, title: { "Delete the \($0.date.description) session for \($0.clientName)?" },
                       message: { _ in "This can't be undone." }) { s in
            model.perform { try model.store.deleteSession(s.id) }
        }
    }

    private func find(_ ids: Set<Session.ID>) -> Session? {
        ids.first.flatMap { id in model.sessions.first { $0.id == id } }
    }

    private func startNew() {
        guard !model.activeClients.isEmpty else {
            model.section = .clients
            return
        }
        do { editing = try model.store.newSession() } catch { model.errorMessage = error.localizedDescription }
    }
}

struct SessionForm: View {
    @EnvironmentObject private var model: AppModel
    @State var session: Session
    /// Bumped when defaults are refilled, so the text fields pick up new values.
    @State private var defaultsRevision = 0

    /// Active clients, plus this session's own client if it has been archived.
    private var pickerClients: [Client] {
        model.clients.filter { !$0.isArchived || $0.id == session.clientID }
    }

    var body: some View {
        EditSheet(title: session.id == 0 ? "New Session" : "Edit Session",
                  canSave: session.clientID != 0,
                  save: {
                      session.notes = session.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                      return model.perform { try model.store.save(session) }
                  }) {
            Section {
                Picker("Client", selection: $session.clientID) {
                    if session.clientID == 0 { Text("Choose…").tag(Int64(0)) }
                    ForEach(pickerClients) { Text($0.fullName).tag($0.id) }
                }
                DatePicker("Date", selection: LocalDate.binding($session.date), displayedComponents: .date)
            }
            Section {
                IntField(title: "Minutes", value: $session.durationMinutes)
                    .id("minutes-\(defaultsRevision)")
                MoneyField(title: "Amount ($)", cents: $session.amountCents)
                    .id("amount-\(defaultsRevision)")
                TextField("CPT code", text: $session.cptCode, prompt: Text(ViCompCore.Settings.fallbackCPTCode))
            } footer: {
                Text("New sessions start with the client's county defaults, or the defaults from Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Notes (shown as the line description on the invoice)") {
                TextEditor(text: $session.notes)
                    .frame(minHeight: 60)
            }
        }
        .onChange(of: session.clientID) { clientID in
            guard session.id == 0, let defaults = try? model.store.newSession(clientID: clientID) else { return }
            session.durationMinutes = defaults.durationMinutes
            session.amountCents = defaults.amountCents
            session.cptCode = defaults.cptCode
            defaultsRevision += 1
        }
    }
}
