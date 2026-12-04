import AppKit
import PDFKit
import SwiftUI
import ViCompCore

/// Renders invoices to US Letter PDF on this Mac (no external service).
@MainActor
enum InvoicePDF {
    static let defaultDescription = "Counseling session"

    static let pageSize = CGSize(width: 612, height: 792)  // US Letter, points
    // Row budgets per page, sized for two-line descriptions so nothing overflows.
    static let firstPageRows = 8
    static let otherPageRows = 15
    static let footerRows = 3

    static func data(for d: InvoiceDetail) -> Data {
        let pages = Pagination.pages(count: d.sessions.count, firstPage: firstPageRows,
                                     otherPages: otherPageRows, footerRows: footerRows)
        let out = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        let info: [CFString: Any] = [
            kCGPDFContextTitle: "Invoice \(d.invoice.number)",
            kCGPDFContextCreator: AppInfo.name,
        ]
        guard let consumer = CGDataConsumer(data: out as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else { return Data() }

        for (index, range) in pages.enumerated() {
            let page = InvoicePage(detail: d, rows: range, pageNumber: index + 1, pageCount: pages.count)
            let renderer = ImageRenderer(content: page)
            renderer.proposedSize = ProposedViewSize(pageSize)
            renderer.render { _, draw in
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return out as Data
    }

    /// Asks where to save, then writes the PDF there.
    static func save(_ d: InvoiceDetail, model: AppModel) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = d.fileName
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data(for: d).write(to: url, options: .atomic)
        } catch {
            model.errorMessage = "Couldn't save the PDF: \(error.localizedDescription)"
        }
    }

    static func save(invoiceID: Int64, model: AppModel) {
        do { save(try model.store.invoiceDetail(invoiceID), model: model) } catch {
            model.errorMessage = error.localizedDescription
        }
    }

    /// Opens the standard Print dialog (which also offers Save as PDF).
    static func print(_ d: InvoiceDetail) {
        guard let doc = PDFDocument(data: data(for: d)) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.jobDisposition = .spool
        guard let op = doc.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
        // The print dialog's "Save as PDF" names the file after the job title.
        op.jobTitle = String(d.fileName.dropLast(".pdf".count))
        op.runModal(for: NSApp.keyWindow ?? NSWindow(), delegate: nil, didRun: nil, contextInfo: nil)
    }
}

/// One printed page. Always light, whatever the app's appearance.
private struct InvoicePage: View {
    let detail: InvoiceDetail
    let rows: Range<Int>
    let pageNumber: Int
    let pageCount: Int

    private let ink = Color(red: 0.10, green: 0.10, blue: 0.10)
    private let muted = Color(red: 0.40, green: 0.40, blue: 0.40)
    private let rule = Color(red: 0.85, green: 0.85, blue: 0.85)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if pageNumber == 1 { header } else { continuation }
            if !rows.isEmpty { table }
            if pageNumber == pageCount { footer }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                if pageCount > 1 { Text("Page \(pageNumber) of \(pageCount)") }
            }
            .font(.system(size: 8))
            .foregroundColor(muted)
        }
        .font(.system(size: 10))
        .foregroundColor(ink)
        .padding(36)
        .frame(width: InvoicePDF.pageSize.width, height: InvoicePDF.pageSize.height, alignment: .topLeading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    let f = detail.from
                    if !f.practiceName.isEmpty {
                        Text(f.practiceName).font(.system(size: 13, weight: .semibold)).padding(.bottom, 2)
                    }
                    lines(f.clinicianName, f.address, cityLine(city: f.city, state: f.state, zip: f.zip),
                          f.phone, f.email,
                          f.npi.isEmpty ? "" : "NPI: \(f.npi)", f.taxID.isEmpty ? "" : "Tax ID: \(f.taxID)")
                        .font(.system(size: 9))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("INVOICE").font(.system(size: 22, weight: .bold))
                    Text("Invoice #: \(detail.invoice.number)").foregroundColor(muted)
                    Text("Date: \(detail.invoice.date.us)").foregroundColor(muted)
                }
            }

            column("Service For") {
                lines("Name: \(detail.client.fullName)",
                      detail.client.dateOfBirth.map { "DOB: \($0.us)" } ?? "",
                      detail.client.claimNumber.isEmpty ? "" : "Claim #: \(detail.client.claimNumber)")
            }

            column("Bill To") {
                if let c = detail.county {
                    Text(c.name).fontWeight(.semibold)
                    lines(c.contactName.isEmpty ? "" : "Attn: \(c.contactName)", c.address,
                          cityLine(city: c.city, state: c.state, zip: c.zip), c.phone, c.email)
                }
            }
            .padding(.bottom, 4)
        }
        .padding(.bottom, 16)
    }

    private var continuation: some View {
        Text("Invoice \(detail.invoice.number) (continued)")
            .foregroundColor(muted)
            .padding(.bottom, 12)
    }

    private var table: some View {
        VStack(spacing: 0) {
            row(date: "DATE", description: "SERVICE DESCRIPTION", cpt: "CPT CODE", length: "LENGTH", amount: "AMOUNT")
                .font(.system(size: 8, weight: .semibold))
                .foregroundColor(muted)
                .background(Color(red: 0.96, green: 0.96, blue: 0.96))
            ForEach(Array(detail.sessions[rows])) { s in
                row(date: s.date.us,
                    description: s.notes.isEmpty ? InvoicePDF.defaultDescription : s.notes,
                    cpt: s.cptCode, length: "\(s.durationMinutes) min", amount: Money.format(s.amountCents))
            }
        }
    }

    private func row(date: String, description: String, cpt: String, length: String, amount: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(date).frame(width: 66, alignment: .leading)
            Text(description).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            Text(cpt).frame(width: 50, alignment: .leading)
            Text(length).frame(width: 50, alignment: .leading)
            Text(amount).frame(width: 74, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { rule.frame(height: 0.75) }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color(red: 0.2, green: 0.2, blue: 0.2).frame(height: 1.5)
            HStack {
                Spacer()
                Text("Total Due").fontWeight(.bold)
                Text(Money.format(detail.totalCents)).fontWeight(.bold).monospacedDigit()
                    .frame(width: 74, alignment: .trailing)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            if !detail.settings.makeChecksPayableTo.isEmpty {
                rule.frame(height: 0.75).padding(.top, 16)
                (Text("Make checks payable to: ") + Text(detail.settings.makeChecksPayableTo).fontWeight(.bold))
                    .padding(.top, 8)
            }
        }
    }

    private func column<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(muted)
                .padding(.bottom, 3)
            content()
                .font(.system(size: 9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func lines(_ values: String...) -> some View {
        ForEach(values.filter { !$0.isEmpty }, id: \.self) { Text($0) }
    }
}
