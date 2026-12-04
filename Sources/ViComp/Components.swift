import Combine
import SwiftUI
import ViCompCore

/// The frame shared by every add/edit sheet: a grouped form with Cancel/Save.
struct EditSheet<Content: View>: View {
    let title: String
    let canSave: Bool
    let save: () -> Bool
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.headline).padding(.top, 16)
            Form { content }
                .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { if save() { dismiss() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A dollar amount typed as text, so it saves even if the field still has focus
/// when Save is clicked (SwiftUI's formatted fields only commit on Return).
struct MoneyField: View {
    let title: String
    @Binding var cents: Int
    @State private var text = ""

    var body: some View {
        TextField(title, text: $text, prompt: Text("0.00"))
            .onAppear { text = Self.string(cents) }
            .onChange(of: text) { newValue in
                if let value = Self.parse(newValue) { cents = value }
            }
    }

    static func string(_ cents: Int) -> String {
        String(format: "%.2f", NSDecimalNumber(decimal: Money.decimal(cents)).doubleValue)
    }

    static func parse(_ s: String) -> Int? {
        let cleaned = s.replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty { return 0 }
        guard let d = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")), d >= 0 else { return nil }
        return Money.cents(d)
    }
}

/// A whole number typed as text (see MoneyField).
struct IntField: View {
    let title: String
    @Binding var value: Int
    @State private var text = ""

    var body: some View {
        TextField(title, text: $text)
            .onAppear { text = String(value) }
            .onChange(of: text) { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { value = 0 } else if let n = Int(trimmed), n >= 0 { value = n }
            }
    }
}

/// A dollar amount that may be left blank (nil), e.g. "use the default".
struct OptionalMoneyField: View {
    let title: String
    @Binding var cents: Int?
    let placeholder: String
    @State private var text = ""

    var body: some View {
        TextField(title, text: $text, prompt: Text(placeholder))
            .onAppear { text = cents.map(MoneyField.string) ?? "" }
            .onChange(of: text) { newValue in
                if newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                    cents = nil
                } else if let value = MoneyField.parse(newValue) {
                    cents = value
                }
            }
    }
}

/// A whole number that may be left blank (nil).
struct OptionalIntField: View {
    let title: String
    @Binding var value: Int?
    let placeholder: String
    @State private var text = ""

    var body: some View {
        TextField(title, text: $text, prompt: Text(placeholder))
            .onAppear { text = value.map(String.init) ?? "" }
            .onChange(of: text) { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { value = nil } else if let n = Int(trimmed), n >= 0 { value = n }
            }
    }
}

extension LocalDate {
    /// A binding for DatePicker, which works in Date.
    static func binding(_ source: Binding<LocalDate>) -> Binding<Date> {
        Binding(get: { source.wrappedValue.date() }, set: { source.wrappedValue = LocalDate($0) })
    }
}

/// Asks before deleting: `.confirmDelete($pending, title:, message:) { delete($0) }`.
extension View {
    func confirmDelete<Item>(
        _ item: Binding<Item?>, title: @escaping (Item) -> String, message: @escaping (Item) -> String,
        perform: @escaping (Item) -> Void
    ) -> some View {
        confirmationDialog(
            item.wrappedValue.map(title) ?? "",
            isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: item.wrappedValue
        ) { value in
            Button("Delete", role: .destructive) { perform(value) }
            Button("Cancel", role: .cancel) {}
        } message: { value in
            Text(message(value))
        }
    }

    /// Opens a "new" form when the File menu asks for one in this section.
    func onNewRequest(_ section: AppSection, model: AppModel, perform: @escaping () -> Void) -> some View {
        onReceive(model.$newRequest) { request in
            guard request == section else { return }
            DispatchQueue.main.async {
                model.newRequest = nil
                perform()
            }
        }
    }
}

/// A placeholder shown in place of an empty table.
struct EmptyState: View {
    let text: String
    let action: String
    let perform: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(text).foregroundStyle(.secondary)
            Button(action, action: perform)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

func matches(_ query: String, _ fields: String...) -> Bool {
    let q = query.trimmingCharacters(in: .whitespaces)
    if q.isEmpty { return true }
    return fields.contains { $0.localizedCaseInsensitiveContains(q) }
}
