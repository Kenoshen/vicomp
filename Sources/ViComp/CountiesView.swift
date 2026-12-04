import SwiftUI
import ViCompCore

struct CountiesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: County.ID?
    @State private var editing: County?
    @State private var deleting: County?
    @State private var query = ""

    private var rows: [County] {
        model.counties.filter { matches(query, $0.name, $0.contactName, $0.city) }
    }

    var body: some View {
        Group {
            if model.counties.isEmpty {
                EmptyState(text: "No counties yet.", action: "New County") { editing = County() }
            } else {
                Table(rows, selection: $selection) {
                    TableColumn("Name", value: \.name)
                    TableColumn("Contact", value: \.contactName)
                    TableColumn("City", value: \.city)
                    TableColumn("State", value: \.state).width(50)
                    TableColumn("Phone", value: \.phone)
                    TableColumn("Email", value: \.email)
                    TableColumn("Rate") { c in
                        if let cents = c.rateCents {
                            Text(Money.format(cents)).monospacedDigit()
                        } else {
                            Text("Default").foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 60, ideal: 80)
                }
                .contextMenu(forSelectionType: County.ID.self) { ids in
                    if let county = find(ids) {
                        Button("Edit…") { editing = county }
                        Button("Delete…") { deleting = county }
                    }
                } primaryAction: { ids in
                    editing = find(ids)
                }
                .onDeleteCommand { deleting = selection.flatMap { find([$0]) } }
            }
        }
        .searchable(text: $query)
        .toolbar {
            Button { editing = County() } label: { Label("New County", systemImage: "plus") }
        }
        .onNewRequest(.counties, model: model) { editing = County() }
        .sheet(item: $editing) { CountyForm(county: $0) }
        .confirmDelete($deleting, title: { "Delete \($0.name)?" },
                       message: { _ in "Clients billed to this county will be unlinked from it." }) { county in
            model.perform { try model.store.deleteCounty(county.id) }
        }
    }

    private func find(_ ids: Set<County.ID>) -> County? {
        ids.first.flatMap { id in model.counties.first { $0.id == id } }
    }
}

struct CountyForm: View {
    @EnvironmentObject private var model: AppModel
    @State var county: County

    var body: some View {
        EditSheet(title: county.id == 0 ? "New County" : "Edit County",
                  canSave: !county.name.trimmingCharacters(in: .whitespaces).isEmpty,
                  save: { model.perform { try model.store.save(county.trimmed) } }) {
            Section {
                TextField("Name", text: $county.name)
                TextField("Contact name", text: $county.contactName)
            }
            Section {
                TextField("Address", text: $county.address)
                TextField("City", text: $county.city)
                TextField("State", text: $county.state)
                TextField("ZIP", text: $county.zip)
            }
            Section {
                TextField("Phone", text: $county.phone)
                TextField("Email", text: $county.email)
            }
            Section {
                OptionalMoneyField(title: "Rate ($)", cents: $county.rateCents,
                                   placeholder: MoneyField.string(model.settings.defaultSessionRateCents))
                OptionalIntField(title: "Length (minutes)", value: $county.sessionMinutes,
                                 placeholder: String(model.settings.defaultSessionMinutes))
                TextField("CPT code", text: $county.cptCode, prompt: Text(model.settings.defaultCPTCode))
            } header: {
                Text("Session defaults")
            } footer: {
                Text("Used for new sessions of this county's clients. Leave a field blank to use the default from Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

extension County {
    var trimmed: County {
        var c = self
        for path in [\County.name, \.contactName, \.address, \.city, \.state, \.zip, \.phone, \.email, \.cptCode] {
            c[keyPath: path] = c[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return c
    }
}
