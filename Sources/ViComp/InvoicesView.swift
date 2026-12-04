import SwiftUI
import ViCompCore

struct InvoicesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var selection: Invoice.ID?
    @State private var deleting: Invoice?
    @State private var creating = false
    @State private var query = ""

    private var rows: [Invoice] {
        model.invoices.filter { matches(query, $0.number, $0.clientName, $0.status.label) }
    }

    var body: some View {
        Group {
            if model.invoices.isEmpty {
                EmptyState(text: "No invoices yet.", action: "New Invoice…") { creating = true }
            } else {
                Table(rows, selection: $selection) {
                    TableColumn("Number", value: \.number)
                    TableColumn("Client", value: \.clientName)
                    TableColumn("Created") { Text(LocalDate($0.createdAt).description).monospacedDigit() }
                    TableColumn("Status") { StatusBadge(status: $0.status) }.width(70)
                    TableColumn("Total") { Text(Money.format($0.totalCents)).monospacedDigit() }
                }
                .contextMenu(forSelectionType: Invoice.ID.self) { ids in
                    if let inv = find(ids) {
                        Button("Open") { openWindow(id: "invoice", value: inv.id) }
                        Button("Save PDF…") { InvoicePDF.save(invoiceID: inv.id, model: model) }
                        Menu("Mark As") {
                            ForEach(InvoiceStatus.allCases) { status in
                                Button(status.label) {
                                    model.perform { try model.store.setStatus(status, invoiceID: inv.id) }
                                }
                            }
                        }
                        Divider()
                        Button("Delete…") { deleting = inv }
                    }
                } primaryAction: { ids in
                    if let inv = find(ids) { openWindow(id: "invoice", value: inv.id) }
                }
                .onDeleteCommand { deleting = selection.flatMap { find([$0]) } }
            }
        }
        .searchable(text: $query)
        .toolbar {
            Button { creating = true } label: { Label("New Invoice", systemImage: "plus") }
        }
        .onNewRequest(.invoices, model: model) { creating = true }
        .sheet(isPresented: $creating) {
            NewInvoiceSheet { openWindow(id: "invoice", value: $0) }
        }
        .confirmDelete($deleting, title: { "Delete \($0.number)?" },
                       message: { _ in "Its sessions are marked as not billed again and can go on a new invoice. The invoice number isn't reused." }) { inv in
            model.perform { try model.store.deleteInvoice(inv.id) }
        }
    }

    private func find(_ ids: Set<Invoice.ID>) -> Invoice? {
        ids.first.flatMap { id in model.invoices.first { $0.id == id } }
    }
}

struct StatusBadge: View {
    let status: InvoiceStatus

    var body: some View {
        Text(status.label)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        switch status {
        case .draft: return .secondary
        case .sent: return .orange
        case .paid: return .green
        }
    }
}

/// Pick a client, preview the sessions that will be billed, then create.
struct NewInvoiceSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var clientID: Int64 = 0
    let created: (Int64) -> Void

    private var pending: [Session] {
        _ = model.revision
        return clientID == 0 ? [] : ((try? model.store.uninvoicedSessions(clientID: clientID)) ?? [])
    }

    var body: some View {
        let sessions = pending
        VStack(alignment: .leading, spacing: 14) {
            Text("New Invoice").font(.headline)
            Picker("Client", selection: $clientID) {
                Text("Choose…").tag(Int64(0))
                ForEach(model.activeClients) { c in Text(c.fullName).tag(c.id) }
            }

            if clientID != 0 {
                if sessions.isEmpty {
                    Text("This client has no uninvoiced sessions.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    Table(sessions) {
                        TableColumn("Date") { Text($0.date.description).monospacedDigit() }
                        TableColumn("CPT", value: \.cptCode)
                        TableColumn("Minutes") { Text("\($0.durationMinutes)").monospacedDigit() }
                        TableColumn("Amount") { Text(Money.format($0.amountCents)).monospacedDigit() }
                    }
                    .frame(minHeight: 160)
                    HStack {
                        Text("\(sessions.count) uninvoiced session(s) will be included.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Total \(Money.format(sessions.reduce(0) { $0 + $1.amountCents }))")
                            .font(.headline).monospacedDigit()
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create Invoice") {
                    var newID: Int64 = 0
                    if model.perform({ newID = try model.store.createInvoice(clientID: clientID) }) {
                        dismiss()
                        created(newID)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(sessions.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}
