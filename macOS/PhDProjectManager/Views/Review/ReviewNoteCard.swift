import SwiftUI
import SwiftData
import AppKit

/// Autosaved notes with navigation to previous reporting periods.
/// Identify the view by period so pending edits are saved when switching.
struct ReviewNoteCard: View {
    let period: StatsPeriod
    let interval: DateInterval
    /// Summary inserted for the current period.
    let summary: String
    var onSelectPeriod: (Date) -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \ReviewNote.periodStart, order: .reverse) private var notes: [ReviewNote]

    @State private var text = ""
    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?

    private var current: ReviewNote? {
        notes.first { $0.periodRaw == period.rawValue && interval.contains($0.periodStart) && $0.periodStart < interval.end }
    }

    private var pastNotes: [ReviewNote] {
        notes.filter { $0.periodRaw == period.rawValue && $0.periodStart < interval.start }
    }

    var body: some View {
        SectionCard(title: "Review Notes") {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.appBody)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 150)
                    .padding(6)
                if text.isEmpty {
                    Text("What went well this \(period.title)? What was difficult? What comes next?")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .allowsHitTesting(false)
                }
            }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 10) {
                Button("Insert Template") { insert(ReviewNoteStore.template(for: period)) }
                Button("Insert Summary") { insert(summary) }
                Spacer()
                if let note = current {
                    Text("Saved · \(Fmt.dayTime(note.updatedAt))")
                        .font(.appCallout)
                        .foregroundStyle(.secondary)
                }
            }
            .controlSize(.small)

            if !pastNotes.isEmpty {
                Divider()
                Text("Past Notes").font(.appSubheadline.weight(.semibold))
                ForEach(pastNotes.prefix(5)) { note in
                    Button { onSelectPeriod(note.periodStart) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rangeTitle(for: note))
                                .font(.appCallout.weight(.medium))
                            Text(preview(note.text))
                                .font(.appCallout)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("View this \(period.title)")
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: text) { _, _ in scheduleSave() }
        .onDisappear(perform: saveNow)
        .onReceive(NotificationCenter.default.publisher(for: .plannerWillChangeStore)) { _ in
            saveNow()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            saveNow()
        }
    }

    // MARK: - Persistence

    private func load() {
        guard !loaded else { return }
        text = ReviewNoteStore.note(for: period, in: interval, context: context)?.text ?? ""
        loaded = true
    }

    /// Save after one second of inactivity.
    private func scheduleSave() {
        guard loaded else { return }
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            saveNow()
        }
    }

    private func saveNow() {
        guard loaded else { return }
        saveTask?.cancel()
        ReviewNoteStore.save(text, for: period, in: interval, context: context)
    }

    private func insert(_ snippet: String) {
        if text.isEmpty {
            text = snippet
        } else {
            text += (text.hasSuffix("\n") ? "\n" : "\n\n") + snippet
        }
    }

    // MARK: - Display

    private func rangeTitle(for note: ReviewNote) -> String {
        let iv = period.interval(containing: note.periodStart)
        return "\(Fmt.monthDay(iv.start)) – \(Fmt.monthDay(iv.end.addingTimeInterval(-1)))"
    }

    private func preview(_ text: String) -> String {
        text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}
