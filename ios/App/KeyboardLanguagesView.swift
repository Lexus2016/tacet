import SwiftUI
import UIKit

/// The same short setup is used in Settings and the first-run tour.
/// Ті самі короткі кроки підключення використані в налаштуваннях і під час першого запуску.
struct KeyboardSetupSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("1. Open iPhone Settings", systemImage: "gearshape")
                .font(.headline)
            Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("keyboard-system-settings")
            VStack(alignment: .leading, spacing: 4) {
                Text("2. Add your languages").font(.headline)
                Text("Tap Keyboards. Turn on the Tacet languages you need.")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("3. Allow voice typing").font(.headline)
                Text("Turn on Allow Full Access for dictation. Typing works without it.")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct KeyboardLanguagesView: View {
    var body: some View {
        Form {
            Section { KeyboardSetupSteps().padding(.vertical, 4) }
            Section("Start typing") {
                Text("Open a message. Hold the globe key and choose a Tacet language.")
            }
            Section("Use your voice") {
                Text("Tap the microphone on the Tacet keyboard. If needed, Tacet opens to enable dictation. Return to your message to continue.")
            }
            Section {
                DisclosureGroup("More help") {
                    Text("If you cannot find Keyboards: open Settings → General → Keyboard → Keyboards → Add New Keyboard. Choose Tacet, then a language.")
                    Text("Open each Tacet language and turn on Allow Full Access for voice typing.")
                    Text("Optional: assign Enable Tacet dictation to the iPhone Action Button in Settings.")
                }
                DisclosureGroup("Available languages") {
                    ForEach(KeyboardLayout.allCases) { layout in Text(layout.name) }
                }
            }
        }
        .navigationTitle("Set up keyboard")
    }
}
