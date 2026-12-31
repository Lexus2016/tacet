import AppKit
import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var controller: DictationController
    @Environment(\.colorScheme) private var scheme
    @State private var selection: HistoryEntry.ID?
    @State private var search = ""
    @State private var showingRaw = false
    @State private var entryToDelete: HistoryEntry?
    @State private var found: [HistoryEntry]?
    @State private var confirmsDeletingAll = false

    private let previewEntries: [HistoryEntry]?

    init(entries: [HistoryEntry]? = nil) {
        previewEntries = entries
    }

    private var source: [HistoryEntry] {
        previewEntries ?? controller.history
    }

    private var filtered: [HistoryEntry] {
        let needle = searchText
        guard !needle.isEmpty else { return source }
        // Recent dictations match at once; the search of the whole history replaces them a moment later.
        // Недавні диктування знаходимо одразу; пошук по всій історії за мить їх замінює.
        return found ?? source.filter { $0.matches(needle) }
    }

    private var searchText: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private struct SearchRequest: Equatable {
        let text: String
        let revision: HistoryEntry.ID?
    }

    private var selected: HistoryEntry? {
        guard let selection else { return nil }
        return source.first { $0.id == selection } ?? found?.first { $0.id == selection }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 292)

            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(width: 1)

            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(SoftWindowBackground())
        .tint(Theme.accent)
        .onAppear {
            if previewEntries == nil { controller.refreshHistory() }
            if selection == nil { selection = source.first?.id }
        }
        .task(id: SearchRequest(text: searchText, revision: controller.history.first?.id)) {
            guard previewEntries == nil, !searchText.isEmpty else {
                found = nil
                return
            }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            let result = await HistoryStore.shared.search(searchText)
            if !Task.isCancelled { found = result }
        }
        .confirmationDialog("Delete the whole history?", isPresented: $confirmsDeletingAll) {
            Button("Delete everything", role: .destructive) {
                controller.deleteAll()
                selection = nil
                found = nil
            }
        } message: {
            Text("All transcripts and saved recordings on this Mac will be removed. This cannot be undone.")
        }
        .alert("Delete this dictation?", isPresented: Binding(
            get: { entryToDelete != nil },
            set: { if !$0 { entryToDelete = nil } }
        )) {
            Button("Cancel", role: .cancel) { entryToDelete = nil }
            Button("Delete", role: .destructive) {
                if let entryToDelete {
                    controller.delete(entryToDelete)
                    found?.removeAll { $0.id == entryToDelete.id }
                }
                self.entryToDelete = nil
                selection = nil
            }
        } message: {
            Text("This removes the transcript and its saved recording.")
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("Search", text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                shape
                    .fill(Theme.trackFill(scheme))
                    .overlay(shape.stroke(Color.white.opacity(0.06), lineWidth: 0.8))
            }
            .padding(.horizontal, 14)

            if filtered.isEmpty {
                Spacer()
                Text(search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No dictations yet" : "No matching dictations")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        ForEach(filtered) { entry in
                            Button {
                                selection = entry.id
                                showingRaw = false
                            } label: {
                                HistoryRow(entry: entry, isSelected: entry.id == selection)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(entry.id == selection ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }

            if !source.isEmpty {
                Button("Delete all…") { confirmsDeletingAll = true }
                    .buttonStyle(SoftButtonStyle(destructive: true))
                    .disabled(controller.phase != .idle)
                    .padding(.bottom, 14)
            }
        }
        .padding(.top, 18)
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let entry = selected {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.createdAt, format: .dateTime.day().month().year().hour().minute())
                            .font(.system(size: 15, weight: .semibold))

                        HStack(spacing: 6) {
                            if let engine = entry.engine {
                                SoftChip(text: EngineID.productName(engine), tint: Theme.accent)
                            }
                            if let language = entry.language {
                                SoftChip(text: language.uppercased(), tint: Theme.success)
                            }
                            if entry.status == .unrecovered {
                                SoftChip(text: String(localized: "Not transcribed"), tint: Theme.warning)
                            }
                            if entry.cleanupEngine != nil, entry.cleanupEngine != "none" {
                                SoftChip(text: String(localized: "Corrected"))
                            }
                        }
                    }

                    Spacer()

                    if entry.rawText != nil, entry.rawText != entry.text {
                        Toggle("Raw", isOn: $showingRaw)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .font(.system(size: 11))
                    }
                }

                ScrollView {
                    Text(displayText(entry))
                        .font(.system(size: 14))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .background {
                    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    shape
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.55))
                        .overlay(shape.stroke(Color.white.opacity(0.06), lineWidth: 0.8))
                }

                metadata(entry)

                if let error = entry.error, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    Button("Copy") { controller.copy(entry) }
                        .buttonStyle(SoftProminentButtonStyle())
                        .disabled(entry.text.isEmpty)

                    if entry.original != nil {
                        Button("Copy original") { controller.copyOriginal(entry) }
                            .buttonStyle(SoftButtonStyle())
                            .help("The text as it was before the change")
                    }

                    if entry.status == .unrecovered {
                        Button("Retry") { controller.retry(entry) }
                            .buttonStyle(SoftButtonStyle())
                            .disabled(controller.phase != .idle)
                    }

                    Spacer()

                    Button("Delete") {
                        entryToDelete = entry
                    }
                    .buttonStyle(SoftButtonStyle(destructive: true))
                }
            }
            .padding(22)
            .padding(.top, 18)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(
                        LinearGradient(colors: [Theme.accentStart, Theme.accentEnd],
                                       startPoint: .top, endPoint: .bottom)
                    )
                Text("Select a dictation")
                    .font(.system(size: 13, weight: .medium))
                Text("Your recordings and their text stay here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func displayText(_ entry: HistoryEntry) -> String {
        if showingRaw, let raw = entry.rawText { return raw }
        return entry.text.isEmpty && entry.status == .unrecovered
            ? String(localized: "The engines could not transcribe this recording. It is still on disk — press Retry.")
            : entry.text
    }

    private func metadata(_ entry: HistoryEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            label("Audio", String(format: "%.1f s", entry.duration))
            label("Latency", String(format: "%.2f s", entry.latency))
            if let app = entry.appName {
                label("App", app)
            }
            label("Insertion", entry.inserted ? String(localized: "Inserted") : String(localized: "In History"))
        }
        .font(.caption2.monospacedDigit())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    let isSelected: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if entry.status == .unrecovered {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.warning)
                }
                Text(entry.text.isEmpty ? String(localized: "Not transcribed") : entry.text)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                    .foregroundStyle(entry.text.isEmpty ? .secondary : .primary)
            }

            HStack(spacing: 5) {
                Text(entry.createdAt, format: .dateTime.hour().minute())
                if let engine = entry.engine {
                    Text("·")
                    Text(EngineID.productName(engine))
                }
                if let language = entry.language {
                    Text("·")
                    Text(language.uppercased())
                }
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            shape
                .fill(isSelected ? Theme.accent.opacity(scheme == .dark ? 0.22 : 0.14)
                                 : Color.white.opacity(scheme == .dark ? 0.045 : 0.5))
                .overlay(
                    shape.stroke(isSelected ? Theme.accent.opacity(0.45) : Color.white.opacity(scheme == .dark ? 0.05 : 0.7),
                                 lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(isSelected ? 0.18 : 0.06), radius: 4, x: 0, y: 2)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
