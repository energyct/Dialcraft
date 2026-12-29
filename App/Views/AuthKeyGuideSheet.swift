import SwiftUI

/// Step-by-step in-app guide explaining what the Xiaomi BLE Auth Key is and how to retrieve it safely.
/// Dialcraft never asks for Xiaomi credentials and never connects to cloud servers.
struct AuthKeyGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Your band, your key", systemImage: "lock.shield.fill")
                            .font(.headline)
                            .foregroundColor(SemanticTone.green.color)
                        Text("Xiaomi Smart Band 11 encrypts its Bluetooth channel with a unique 16-byte key (32 hexadecimal characters) called the Auth Key. Dialcraft never asks for your Xiaomi password and never connects to external servers.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Method 1 — Import from Mi Fitness (recommended)") {
                    guideStep(
                        number: "1",
                        title: "Tap \"Import from Mi Fitness (no password)\" in Settings",
                        detail: "Zero password, zero internet, 100% local on your iPhone."
                    )
                    guideStep(
                        number: "2",
                        title: "Navigate to manifest.sqlite",
                        detail: "In the Files picker open: On My iPhone → Mi Fitness → MHWCahe → (folder) → VirtualDevice_registerList → manifest.sqlite (or pick the VirtualDevice_registerList folder)."
                    )
                    guideStep(
                        number: "3",
                        title: "Force-close Mi Fitness before connecting",
                        detail: "Dialcraft reads only the 32-hex Auth Key into your Keychain and discards the temporary copy immediately. Swipe Mi Fitness away before connecting in My Band."
                    )
                }

                Section("Method 2 — Manual setup (alternative)") {
                    guideStep(
                        number: "1",
                        title: "Retrieve your Auth Key locally",
                        detail: "Use a trusted open-source community tool or guide on your computer or phone to read the key tied to your own Xiaomi account."
                    )
                    guideStep(
                        number: "2",
                        title: "Copy only the 32 hex characters",
                        detail: "A valid Auth Key contains only digits 0–9 and letters A–F (e.g. 32 characters long). Prefixes like 0x, spaces, colons, or hyphens are removed automatically."
                    )
                    guideStep(
                        number: "3",
                        title: "Paste it in Settings → Auth Key",
                        detail: "Watch the live counter reach 32 / 32 hex. Once saved, it stays exclusively inside your iPhone's encrypted Keychain."
                    )
                }

                Section("Trusted open-source guides") {
                    if let guideURL = URL(string: "https://gadgetbridge.org/basics/pairing/xiaomi-auth-key/") {
                        Link(destination: guideURL) {
                            Label("Gadgetbridge Auth Key Guide", systemImage: "book.fill")
                        }
                    }
                    if let toolURL = URL(string: "https://codeberg.org/argrento/huami-token") {
                        Link(destination: toolURL) {
                            Label("huami-token (open-source tool)", systemImage: "terminal.fill")
                        }
                    }
                }

                Section("Common mistakes") {
                    Label("A 64+ character string is usually a cloud token, not the 32-character BLE Auth Key.", systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Label("Never share your Auth Key publicly in GitHub issues or screenshots.", systemImage: "hand.raised.fill")
                        .font(.caption)
                        .foregroundColor(SemanticTone.orange.color)
                }
            }
            .navigationTitle("Auth Key Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func guideStep(number: String, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption.bold())
                .foregroundColor(.accentColor)
                .padding(6)
                .frame(minWidth: 28, minHeight: 28)
                .background(Circle().fill(Color.accentColor.opacity(0.16)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}
