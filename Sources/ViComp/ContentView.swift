import SwiftUI
import ViCompCore

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: sectionBinding) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
        } detail: {
            detail
                .navigationTitle(model.section.title)
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // The sidebar can deselect; keep a section always chosen.
    private var sectionBinding: Binding<AppSection?> {
        Binding(get: { model.section }, set: { if let s = $0 { model.section = s } })
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    @ViewBuilder private var detail: some View {
        switch model.section {
        case .overview: OverviewView()
        case .counties: CountiesView()
        case .clinicians: CliniciansView()
        case .clients: ClientsView()
        case .sessions: SessionsView()
        case .invoices: InvoicesView()
        case .settings: SettingsView()
        }
    }
}

struct OverviewView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    tile("Not yet invoiced", Money.format(model.summary.uninvoicedCents),
                         "\(model.summary.uninvoicedSessions) session(s)", .sessions)
                    tile("Outstanding", Money.format(model.summary.outstandingCents),
                         "\(model.summary.outstandingInvoices) draft or sent invoice(s)", .invoices)
                    tile("Paid", Money.format(model.summary.paidCents), "all time", .invoices)
                }

                HStack(spacing: 10) {
                    Button { model.requestNew(.sessions) } label: { Label("New Session", systemImage: "calendar.badge.plus") }
                    Button { model.requestNew(.clients) } label: { Label("New Client", systemImage: "person.badge.plus") }
                    Button { model.requestNew(.invoices) } label: { Label("New Invoice", systemImage: "doc.badge.plus") }
                }
                .controlSize(.large)

                let todo = remainingSteps
                if !todo.isEmpty {
                    GroupBox("Getting started") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(todo, id: \.text) { step($0.text, $0.target) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 820, alignment: .leading)
        }
    }

    /// Setup steps not done yet; each drops off once the data shows it's done.
    private var remainingSteps: [(text: String, target: AppSection)] {
        let st = model.settings
        let steps: [(String, AppSection, Bool)] = [
            ("Fill in your practice details and session defaults in Settings.", .settings,
             !st.practiceName.isEmpty && st.defaultSessionRateCents > 0),
            ("Add the counties you bill.", .counties, !model.counties.isEmpty),
            ("Add your clinicians.", .clinicians, !model.clinicians.isEmpty),
            ("Add clients and link each to a county and a clinician.", .clients, !model.clients.isEmpty),
            ("Record sessions as they happen.", .sessions, !model.sessions.isEmpty),
            ("Create an invoice for a client: it collects every session not yet billed.", .invoices,
             !model.invoices.isEmpty),
        ]
        return steps.filter { !$0.2 }.map { ($0.0, $0.1) }
    }

    private func tile(_ title: String, _ value: String, _ caption: String, _ target: AppSection) -> some View {
        Button { model.section = target } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(value).font(.title.weight(.semibold)).monospacedDigit()
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func step(_ text: String, _ target: AppSection) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: "circle").foregroundStyle(.secondary)
            Text(text)
            Spacer()
            Button(target.title) { model.section = target }
                .buttonStyle(.link)
        }
    }
}

struct PrivacyNote: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GroupBox {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield").font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your data stays on this Mac").font(.headline)
                    Text("""
                        Everything you enter is stored only in a file on this computer, readable only by \
                        your user account. ViComp never sends it anywhere. The only time it goes online is \
                        to check for a newer version of the app.
                        """)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Back up regularly with File → Back Up Data… If this Mac is lost, so is any data not backed up.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Back Up Data…") { model.backUp() }
                        Button("Show Data in Finder") { model.revealDatabase() }
                    }
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            .padding(6)
        }
    }
}
