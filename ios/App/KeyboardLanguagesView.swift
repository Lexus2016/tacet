import SwiftUI
import UIKit

struct KeyboardLanguagesView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Text("Add and remove Tacet languages in iPhone Settings. Each language is a separate keyboard in the system globe menu.")
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .accessibilityIdentifier("keyboard-system-settings")
            }
            Section("Set up your languages") {
                Text("Go to General → Keyboard → Keyboards → Add New Keyboard, then select the Tacet languages you need.")
                Text("Hold the globe key to choose a keyboard. Tap it to switch to the next one.")
                Text("For dictation, turn on Allow Full Access for each Tacet keyboard you add.")
            }
            Section("Available languages") {
                ForEach(KeyboardLayout.allCases) { layout in
                    Text("Tacet — \(layout.name)")
                }
            }
        }
        .navigationTitle("Keyboard languages")
    }
}
