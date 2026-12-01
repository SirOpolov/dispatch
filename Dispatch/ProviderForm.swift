import GlassUI
import SwiftUI

struct ProviderForm: View {
    @Environment(Store.self) private var store
    @State private var provider: Provider
    private let original: Provider
    private let editing: Bool

    init(provider: Provider? = nil) {
        let value = provider ?? Provider()
        _provider = State(initialValue: value)
        original = value
        editing = provider != nil
    }

    var body: some View {
        let errors = providerErrors(provider)
        FormSheet(editing ? "Edit Provider" : "Add Provider", isDirty: provider != original, errors: errors) {
            store.save(provider)
        } content: {
            Section {
                TextField("Name", text: $provider.name)
            }
            Section("Incoming (IMAP)") {
                TextField("Server", text: $provider.imapHost)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                ValueField("Port", text: numberText($provider.imapPort), keyboard: .numberPad)
            }
            Section {
                TextField("Server", text: $provider.smtpHost)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                ValueField("Port", text: numberText($provider.smtpPort), keyboard: .numberPad)
            } header: {
                Text("Outgoing (SMTP)")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Ports 993 and 465 use SSL/TLS, all others STARTTLS.")
                    ErrorText(errors)
                }
            }
        }
    }
}
