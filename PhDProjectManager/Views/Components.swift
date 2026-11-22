import SwiftUI

/// Circular progress in a project's color, optionally with the percentage in the middle.
struct ProgressRing: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 4
    var labelFont: Font = .system(size: 9, weight: .bold).monospacedDigit()
    var showsLabel = true

    var body: some View {
        let percent = Int((progress * 100).rounded())
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, progress))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if showsLabel {
                Text("\(percent)")
                    .font(labelFont)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(percent) percent complete")
    }
}

/// "Due Dec 1 · 9 days left" chip; opens a date picker. Shows "Add Deadline" when empty.
struct DeadlinePill: View {
    @Binding var date: Date?
    var compact = false
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: { label }
            .buttonStyle(.plain)
            .help(date == nil ? "Add a deadline" : "Change the deadline")
            .popover(isPresented: $editing, arrowEdge: .bottom) {
                DeadlineEditor(date: $date)
            }
    }

    @ViewBuilder
    private var label: some View {
        if let date {
            let days = Calendar.app.daysBetween(Date(), date)
            let urgent = days <= 3
            Label {
                Text(compact ? Fmt.monthDay(date) : "Due \(Fmt.monthDay(date)) · \(Self.relative(days))")
            } icon: {
                Image(systemName: days < 0 ? "exclamationmark.circle.fill" : "calendar")
            }
            .font(.appCallout.weight(.medium))
            .foregroundStyle(urgent ? Color.orange : Color.secondary)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background((urgent ? Color.orange : Color.primary).opacity(0.08), in: Capsule())
        } else {
            Label("Add Deadline", systemImage: "calendar.badge.plus")
                .font(.appCallout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Color.primary.opacity(0.05), in: Capsule())
        }
    }

    static func relative(_ days: Int) -> String {
        switch days {
        case ..<0: return "\(-days) days overdue"
        case 0: return "today"
        case 1: return "tomorrow"
        default: return "\(days) days left"
        }
    }
}

private struct DeadlineEditor: View {
    @Binding var date: Date?

    private var defaultDate: Date {
        let cal = Calendar.app
        let base = cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: Date())) ?? Date()
        return cal.date(bySettingHour: 18, minute: 0, second: 0, of: base) ?? base
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("Deadline", selection: Binding(get: { date ?? defaultDate }, set: { date = $0 }),
                       displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            if date != nil {
                Button("Remove Deadline", role: .destructive) { date = nil }
                    .buttonStyle(.borderless)
            }
        }
        .padding(14)
    }
}
