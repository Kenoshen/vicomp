import SwiftUI
import ViCompCore

struct ClientsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: Client.ID?
    @State private var editing: Client?
    @State private var deleting: Client?
    @State private var newSession: Session?
    @State private var query = ""

    private var rows: [Client] {
        model.clients.filter {
            matches(query, $0.fullName, $0.countyName, $0.clinicianName, $0.claimNumber, $0.isArchived ? "Archived" : "")
        }
    }

    var body: some View {
        Group {
            if model.clients.isEmpty {
                EmptyState(text: "No clients yet.", action: "New Client") { editing = Client() }
            } else {
                Table(rows, selection: $selection) {
                    TableColumn("Name") { c in
                        HStack(spacing: 6) {
                            Text(c.fullName)
                            if c.isArchived { ArchivedBadge() }
                        }
                    }
                    TableColumn("Date of Birth") { Text($0.dateOfBirth?.description ?? "") }
                    TableColumn("County", value: \.countyName)
                    TableColumn("Clinician", value: \.clinicianName)
                    TableColumn("Claim #", value: \.claimNumber)
                }
                .contextMenu(forSelectionType: Client.ID.self) { ids in
                    if let c = find(ids) {
                        Button("Edit…") { editing = c }
                        if !c.isArchived {
                            Button("New Session…") { addSession(for: c) }
                        }
                        Divider()
                        Button(c.isArchived ? "Unarchive" : "Archive") {
                            model.perform { try model.store.setArchived(!c.isArchived, clientID: c.id) }
                        }
                        Button("Delete…") { deleting = c }
                    }
                } primaryAction: { ids in
                    editing = find(ids)
                }
                .onDeleteCommand { deleting = selection.flatMap { find([$0]) } }
            }
        }
        .searchable(text: $query)
        .toolbar {
            Button { editing = Client() } label: { Label("New Client", systemImage: "plus") }
        }
        .onNewRequest(.clients, model: model) { editing = Client() }
        .sheet(item: $editing) { ClientForm(client: $0) }
        .sheet(item: $newSession) { SessionForm(session: $0) }
        .confirmDelete($deleting, title: { "Delete \($0.fullName)?" },
                       message: { _ in "They, their sessions and their invoices will no longer appear anywhere in ViComp. To keep them in the client list but out of pickers, archive them instead." }) { c in
            model.perform { try model.store.deleteClient(c.id) }
        }
    }

    private func find(_ ids: Set<Client.ID>) -> Client? {
        ids.first.flatMap { id in model.clients.first { $0.id == id } }
    }

    private func addSession(for client: Client) {
        do { newSession = try model.store.newSession(clientID: client.id) } catch {
            model.errorMessage = error.localizedDescription
        }
    }
}

struct ArchivedBadge: View {
    var body: some View {
        Text("Archived")
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Color.secondary.opacity(0.18), in: Capsule())
            .foregroundStyle(.secondary)
    }
}

struct ClientForm: View {
    @EnvironmentObject private var model: AppModel
    @State var client: Client

    var body: some View {
        EditSheet(title: client.id == 0 ? "New Client" : "Edit Client",
                  canSave: !client.firstName.trimmingCharacters(in: .whitespaces).isEmpty
                      && !client.lastName.trimmingCharacters(in: .whitespaces).isEmpty,
                  save: { model.perform { try model.store.save(client.trimmed) } }) {
            Section {
                TextField("First name", text: $client.firstName)
                TextField("Last name", text: $client.lastName)
                Toggle("Date of birth known", isOn: hasBirthDate)
                if client.dateOfBirth != nil {
                    DatePicker("Date of birth", selection: birthDate, displayedComponents: .date)
                }
            }
            Section {
                Picker("County", selection: $client.countyID) {
                    Text("None").tag(Int64?.none)
                    ForEach(model.counties) { Text($0.name).tag(Int64?.some($0.id)) }
                }
                Picker("Clinician", selection: $client.clinicianID) {
                    Text("None").tag(Int64?.none)
                    ForEach(model.clinicians) { Text($0.name).tag(Int64?.some($0.id)) }
                }
                TextField("Claim number", text: $client.claimNumber)
            }
            Section("Notes") {
                TextEditor(text: $client.notes)
                    .frame(minHeight: 60)
            }
        }
    }

    private var hasBirthDate: Binding<Bool> {
        Binding(get: { client.dateOfBirth != nil },
                set: { client.dateOfBirth = $0 ? (client.dateOfBirth ?? LocalDate(year: 1990, month: 1, day: 1)) : nil })
    }

    private var birthDate: Binding<Date> {
        Binding(get: { (client.dateOfBirth ?? .today).date() }, set: { client.dateOfBirth = LocalDate($0) })
    }
}

extension Client {
    var trimmed: Client {
        var c = self
        for path in [\Client.firstName, \.lastName, \.claimNumber, \.notes] {
            c[keyPath: path] = c[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return c
    }
}
