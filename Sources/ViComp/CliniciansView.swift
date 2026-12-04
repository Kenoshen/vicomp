import SwiftUI
import ViCompCore

struct CliniciansView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: Clinician.ID?
    @State private var editing: Clinician?
    @State private var deleting: Clinician?
    @State private var query = ""

    private var rows: [Clinician] {
        model.clinicians.filter { matches(query, $0.name, $0.credentials, $0.npi, $0.email) }
    }

    private var selected: Clinician? {
        selection.flatMap { id in model.clinicians.first { $0.id == id } }
    }

    var body: some View {
        Group {
            if model.clinicians.isEmpty {
                EmptyState(text: "No clinicians yet.", action: "New Clinician") { editing = Clinician() }
            } else {
                VSplitView {
                    Table(rows, selection: $selection) {
                        TableColumn("Name", value: \.name)
                        TableColumn("Credentials", value: \.credentials)
                        TableColumn("NPI", value: \.npi)
                        TableColumn("Phone", value: \.phone)
                        TableColumn("Email", value: \.email)
                    }
                    .contextMenu(forSelectionType: Clinician.ID.self) { ids in
                        if let c = find(ids) {
                            Button("Edit…") { editing = c }
                            Button("Delete…") { deleting = c }
                        }
                    } primaryAction: { ids in
                        editing = find(ids)
                    }
                    .onDeleteCommand { deleting = selected }
                    .frame(minHeight: 160)

                    Group {
                        if let selected {
                            ClinicianDetail(clinician: selected) { editing = selected }
                        } else {
                            Text("Select a clinician to see their clients.")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(minHeight: 180)
                }
            }
        }
        .searchable(text: $query)
        .toolbar {
            Button { editing = Clinician() } label: { Label("New Clinician", systemImage: "plus") }
        }
        .onNewRequest(.clinicians, model: model) { editing = Clinician() }
        .sheet(item: $editing) { ClinicianForm(clinician: $0) }
        .confirmDelete($deleting, title: { "Delete \($0.name)?" },
                       message: { _ in "Their clients stay, unlinked from this clinician." }) { c in
            model.perform { try model.store.deleteClinician(c.id) }
        }
    }

    private func find(_ ids: Set<Clinician.ID>) -> Clinician? {
        ids.first.flatMap { id in model.clinicians.first { $0.id == id } }
    }
}

/// The clinician's details and the clients they see.
private struct ClinicianDetail: View {
    @EnvironmentObject private var model: AppModel
    let clinician: Clinician
    let edit: () -> Void

    private var clients: [Client] { model.clients.filter { $0.clinicianID == clinician.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(clinician.fullName).font(.headline)
                    let contact = [clinician.phone, clinician.email].filter { !$0.isEmpty }
                    if !contact.isEmpty { Text(contact.joined(separator: " · ")) }
                    let address = [clinician.address, cityLine(city: clinician.city, state: clinician.state, zip: clinician.zip)]
                        .filter { !$0.isEmpty }
                    if !address.isEmpty { Text(address.joined(separator: ", ")) }
                    let ids = [clinician.npi.isEmpty ? "" : "NPI \(clinician.npi)",
                               clinician.taxID.isEmpty ? "" : "Tax ID \(clinician.taxID)"].filter { !$0.isEmpty }
                    if !ids.isEmpty { Text(ids.joined(separator: " · ")).foregroundStyle(.secondary) }
                }
                Spacer()
                Button("Edit Clinician…", action: edit)
            }
            Text("Clients (\(clients.count))").font(.subheadline.weight(.semibold))
            Table(clients) {
                TableColumn("Name", value: \.fullName)
                TableColumn("County", value: \.countyName)
                TableColumn("Claim #", value: \.claimNumber)
            }
        }
        .padding(12)
    }
}

struct ClinicianForm: View {
    @EnvironmentObject private var model: AppModel
    @State var clinician: Clinician

    var body: some View {
        EditSheet(title: clinician.id == 0 ? "New Clinician" : "Edit Clinician",
                  canSave: !clinician.firstName.trimmingCharacters(in: .whitespaces).isEmpty
                      && !clinician.lastName.trimmingCharacters(in: .whitespaces).isEmpty,
                  save: { model.perform { try model.store.save(clinician.trimmed) } }) {
            Section {
                TextField("First name", text: $clinician.firstName)
                TextField("Last name", text: $clinician.lastName)
                TextField("Credentials", text: $clinician.credentials, prompt: Text("LCSW"))
            }
            Section {
                TextField("NPI", text: $clinician.npi)
                TextField("Tax ID", text: $clinician.taxID)
            } footer: {
                Text("Leave address, contact or ID fields blank to use the practice details from Settings on this clinician's invoices.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                TextField("Address", text: $clinician.address)
                TextField("City", text: $clinician.city)
                TextField("State", text: $clinician.state)
                TextField("ZIP", text: $clinician.zip)
            }
            Section {
                TextField("Phone", text: $clinician.phone)
                TextField("Email", text: $clinician.email)
            }
        }
    }
}

extension Clinician {
    var trimmed: Clinician {
        var c = self
        for path in [\Clinician.firstName, \.lastName, \.credentials, \.npi, \.taxID, \.address, \.city,
                     \.state, \.zip, \.phone, \.email] {
            c[keyPath: path] = c[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return c
    }
}
