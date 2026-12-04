import SwiftUI
import ViCompCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var draft = ViCompCore.Settings()
    @State private var loadedRevision = -1
    @State private var saved = false

    var body: some View {
        Form {
            Section {
                TextField("Practice name", text: $draft.practiceName, prompt: Text("Rivera Counseling LLC"))
                TextField("Address", text: $draft.address)
                TextField("City", text: $draft.city)
                TextField("State", text: $draft.state)
                TextField("ZIP", text: $draft.zip)
                TextField("Phone", text: $draft.phone)
                TextField("Email", text: $draft.email)
                TextField("Tax ID", text: $draft.taxID)
                TextField("NPI", text: $draft.npi)
            } header: {
                Text("Practice / billing details")
            } footer: {
                Text("The invoice \"From\" block. A clinician with their own value for any of these fields overrides it on their invoices; blank clinician fields fall back here.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                TextField("Make checks payable to", text: $draft.makeChecksPayableTo,
                          prompt: Text("Rivera Counseling LLC"))
            } header: {
                Text("Invoice footer")
            } footer: {
                Text("Shown at the bottom of every invoice PDF.").font(.caption).foregroundStyle(.secondary)
            }

            Section {
                MoneyField(title: "Default rate ($)", cents: $draft.defaultSessionRateCents)
                    .id("rate-\(loadedRevision)")
                IntField(title: "Default length (minutes)", value: $draft.defaultSessionMinutes)
                    .id("minutes-\(loadedRevision)")
                TextField("Default CPT code", text: $draft.defaultCPTCode, prompt: Text(ViCompCore.Settings.fallbackCPTCode))
            } header: {
                Text("Session defaults")
            } footer: {
                Text("Used to fill in a new session. Every value can still be changed per session.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    if saved { Text("Saved").foregroundStyle(.secondary) }
                    Spacer()
                    Button("Revert") { load() }
                        .disabled(draft == model.settings)
                    Button("Save Settings") {
                        if model.perform({ try model.store.save(trimmed(draft)) }) {
                            load()
                            saved = true
                        }
                    }
                    .keyboardShortcut("s")
                    .disabled(draft == model.settings)
                }
            }

            Section {
                PrivacyNote()
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .onAppear(perform: load)
        .onChange(of: draft) { _ in saved = false }
    }

    private func load() {
        draft = model.settings
        loadedRevision = model.revision
    }

    private func trimmed(_ s: ViCompCore.Settings) -> ViCompCore.Settings {
        var s = s
        for path in [\ViCompCore.Settings.practiceName, \.address, \.city, \.state, \.zip, \.phone, \.email, \.taxID,
                     \.npi, \.makeChecksPayableTo, \.defaultCPTCode] {
            s[keyPath: path] = s[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }
}
