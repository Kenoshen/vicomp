import SwiftUI
import ViCompCore

/// One invoice in its own window.
struct InvoiceDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let invoiceID: Int64

    private var detail: InvoiceDetail? {
        _ = model.revision
        return try? model.store.invoiceDetail(invoiceID)
    }

    var body: some View {
        if let d = detail {
            content(d)
                .navigationTitle(d.invoice.number)
        } else {
            Text("This invoice was deleted.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("Invoice")
        }
    }

    private func content(_ d: InvoiceDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            DatePicker("Invoice date", selection: dateBinding(d), displayedComponents: .date)
                .fixedSize()
                .help("The date printed on the invoice")
            HStack(alignment: .top, spacing: 28) {
                block("From") {
                    let f = d.from
                    line(f.practiceName, bold: true)
                    line(f.clinicianName)
                    line(f.address)
                    line(cityLine(city: f.city, state: f.state, zip: f.zip))
                    line(f.phone.isEmpty ? "" : "Phone: \(f.phone)")
                    line(f.email.isEmpty ? "" : "Email: \(f.email)")
                    line(f.npi.isEmpty ? "" : "NPI: \(f.npi)")
                    line(f.taxID.isEmpty ? "" : "Tax ID: \(f.taxID)")
                }
                block("Bill To (County)") {
                    if let c = d.county {
                        line(c.name, bold: true)
                        line(c.contactName.isEmpty ? "" : "Attn: \(c.contactName)")
                        line(c.address)
                        line(cityLine(city: c.city, state: c.state, zip: c.zip))
                        line(c.phone.isEmpty ? "" : "Phone: \(c.phone)")
                        line(c.email.isEmpty ? "" : "Email: \(c.email)")
                    } else {
                        Text("No county linked to this client").foregroundStyle(.orange)
                    }
                }
                block("Client") {
                    line(d.client.fullName, bold: true)
                    line(d.client.dateOfBirth.map { "DOB: \($0)" } ?? "")
                    line(d.client.claimNumber.isEmpty ? "" : "Claim #: \(d.client.claimNumber)")
                }
                Spacer(minLength: 0)
            }

            Table(d.sessions) {
                TableColumn("Date") { Text($0.date.description).monospacedDigit() }.width(90)
                TableColumn("Service Description") { Text($0.notes.isEmpty ? InvoicePDF.defaultDescription : $0.notes) }
                TableColumn("CPT Code", value: \.cptCode).width(70)
                TableColumn("Length") { Text("\($0.durationMinutes) min").monospacedDigit() }.width(60)
                TableColumn("Amount") { Text(Money.format($0.amountCents)).monospacedDigit() }.width(90)
            }

            HStack(alignment: .firstTextBaseline) {
                if !d.settings.makeChecksPayableTo.isEmpty {
                    Text("Make checks payable to: **\(d.settings.makeChecksPayableTo)**")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Total Due  \(Money.format(d.totalCents))")
                    .font(.title3.weight(.semibold)).monospacedDigit()
            }
        }
        .padding(20)
        .toolbar {
            ToolbarItemGroup {
                Picker("Status", selection: statusBinding(d)) {
                    ForEach(InvoiceStatus.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Invoice status")
                Button { InvoicePDF.print(d) } label: { Label("Print…", systemImage: "printer") }
                    .keyboardShortcut("p")
                Button { InvoicePDF.save(d, model: model) } label: {
                    Label("Save PDF…", systemImage: "square.and.arrow.down")
                }
                .keyboardShortcut("s")
            }
        }
    }

    private func statusBinding(_ d: InvoiceDetail) -> Binding<InvoiceStatus> {
        Binding(get: { d.invoice.status }, set: { status in
            model.perform { try model.store.setStatus(status, invoiceID: d.invoice.id) }
        })
    }

    private func dateBinding(_ d: InvoiceDetail) -> Binding<Date> {
        Binding(get: { d.invoice.date.date() }, set: { date in
            model.perform { try model.store.setDate(LocalDate(date), invoiceID: d.invoice.id) }
        })
    }

    private func block<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.bottom, 2)
            content()
        }
        .textSelection(.enabled)
    }

    @ViewBuilder private func line(_ text: String, bold: Bool = false) -> some View {
        if !text.isEmpty { Text(text).fontWeight(bold ? .semibold : .regular) }
    }
}
