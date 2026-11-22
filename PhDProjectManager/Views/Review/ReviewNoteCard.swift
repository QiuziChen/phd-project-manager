import SwiftUI
import SwiftData
import AppKit

/// 统计页底部的回顾笔记：每个周期一条，自动保存，可跳转到往期笔记。
/// 父视图应以周期作为 .id，切换周期时重建本视图（onDisappear 会保存旧周期的内容）。
struct ReviewNoteCard: View {
    let period: StatsPeriod
    let interval: DateInterval
    /// 插入"本期数据"时使用的摘要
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
        SectionCard(title: "回顾笔记") {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 150)
                    .padding(6)
                if text.isEmpty {
                    Text("这\(period.title)做得好的、遇到的问题、下\(period.title)的重点……")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .allowsHitTesting(false)
                }
            }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 10) {
                Button("插入模板") { insert(ReviewNoteStore.template(for: period)) }
                Button("插入本期数据") { insert(summary) }
                Spacer()
                if let note = current {
                    Text("已保存 · \(Fmt.dayTime(note.updatedAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .controlSize(.small)

            if !pastNotes.isEmpty {
                Divider()
                Text("往期笔记").font(.subheadline.weight(.semibold))
                ForEach(pastNotes.prefix(5)) { note in
                    Button { onSelectPeriod(note.periodStart) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rangeTitle(for: note))
                                .font(.callout.weight(.medium))
                            Text(preview(note.text))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("查看这一\(period.title)")
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: text) { _, _ in scheduleSave() }
        .onDisappear(perform: saveNow)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            saveNow()
        }
    }

    // MARK: - 读写

    private func load() {
        guard !loaded else { return }
        text = ReviewNoteStore.note(for: period, in: interval, context: context)?.text ?? ""
        loaded = true
    }

    /// 停止输入 1 秒后保存，避免每次按键都写库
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

    // MARK: - 显示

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
