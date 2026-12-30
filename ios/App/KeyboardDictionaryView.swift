import SwiftUI

struct KeyboardDictionaryView: View {
    @State private var settings = KeyboardDictionarySettings()
    @State private var loaded = false
    @State private var error: String?
    @State private var editing: KeyboardDictionaryEntry?
    @State private var showingEditor = false
    @State private var confirmingClear = false

    var body: some View {
        Form {
            Section {
                Toggle("Learn from selected suggestions", isOn: Binding(
                    get: { settings.learningEnabled },
                    set: { enabled in
                        var next = settings
                        next.learningEnabled = enabled
                        save(next)
                    }
                ))
                .accessibilityIdentifier("dictionary-learning")
                Button("Clear learned words", role: .destructive) { confirmingClear = true }
            } footer: {
                Text("Tacet remembers words you choose in suggestions and which words follow them. Learning stays on this iPhone and never saves complete messages.")
            }
            .disabled(!loaded)
            Section {
                Toggle("Correct words automatically", isOn: Binding(
                    get: { settings.correctsAutomatically },
                    set: { enabled in
                        var next = settings
                        next.automaticCorrection = enabled
                        save(next)
                    }
                ))
                .accessibilityIdentifier("dictionary-autocorrect")
            } footer: {
                Text("When you finish a word with a space or a punctuation mark, the keyboard replaces an obvious typo by itself. Press delete right after to get your word back; Tacet then remembers it.")
            }
            .disabled(!loaded)
            Section {
                ForEach(settings.entries) { entry in
                    Button {
                        editing = entry
                        showingEditor = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(entry.input).foregroundStyle(.primary)
                                Spacer()
                                Text(entry.layout.code).font(.caption).foregroundStyle(.secondary)
                            }
                            if entry.input != entry.output {
                                Text(entry.output).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    var next = settings
                    next.entries.remove(atOffsets: offsets)
                    save(next)
                }
                Button {
                    editing = nil
                    showingEditor = true
                } label: { Label("Add a word or shortcut", systemImage: "plus") }
                .accessibilityIdentifier("dictionary-add")
            } header: { Text("Your words and shortcuts") }
            footer: {
                Text("Add a name, a specialised word, or a shortcut with its replacement. Choose the same word as the replacement to keep Tacet from suggesting corrections for it. Entries appear as suggestions; they never replace text automatically.")
            }
            .disabled(!loaded)
            if let error {
                Section {
                    Text(error).foregroundStyle(.red)
                    if !loaded { Button("Try again", action: load) }
                }
            }
        }
        .navigationTitle("Your dictionary")
        .task { load() }
        .sheet(isPresented: $showingEditor) {
            KeyboardDictionaryEditor(entry: editing) { entry in
                var next = settings
                try next.add(entry)
                try DictationBridge.setKeyboardDictionarySettings(next)
                settings = next
                error = nil
            }
        }
        .confirmationDialog("Clear learned words?", isPresented: $confirmingClear) {
            Button("Clear learned words", role: .destructive) {
                do { settings = try DictationBridge.clearKeyboardLearning(); error = nil }
                catch { self.error = error.localizedDescription; load() }
            }
        } message: {
            Text("This removes learned words and word combinations. The words and shortcuts you added yourself stay.")
        }
    }

    private func load() {
        do { settings = try DictationBridge.keyboardDictionarySettings(); loaded = true }
        catch { self.error = error.localizedDescription; loaded = false }
    }

    private func save(_ next: KeyboardDictionarySettings) {
        do { try DictationBridge.setKeyboardDictionarySettings(next); settings = next; error = nil }
        catch { self.error = error.localizedDescription }
    }
}

private struct KeyboardDictionaryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var language: KeyboardLayout
    @State private var input: String
    @State private var output: String
    @State private var error: String?
    private let id: UUID
    let onSave: (KeyboardDictionaryEntry) throws -> Void

    init(entry: KeyboardDictionaryEntry?, onSave: @escaping (KeyboardDictionaryEntry) throws -> Void) {
        id = entry?.id ?? UUID()
        _language = State(initialValue: entry?.layout ?? .ukrainian)
        _input = State(initialValue: entry?.input ?? "")
        _output = State(initialValue: entry?.output ?? "")
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Language", selection: $language) {
                    ForEach(KeyboardLayout.allCases) { Text($0.name).tag($0) }
                }
                TextField("Word or shortcut", text: $input)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(language.usesPinyin ? .asciiCapable : .default)
                    .accessibilityIdentifier("dictionary-input")
                TextField("Replacement", text: $output, axis: .vertical)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("dictionary-output")
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Word or shortcut")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try onSave(KeyboardDictionaryEntry(id: id, layout: language, input: input,
                                                              output: output.isEmpty ? input : output))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
