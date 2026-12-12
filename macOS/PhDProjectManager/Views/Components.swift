import SwiftUI

/// "Due Dec 1 · 9 days left" chip; opens a date picker. Shows "Add Deadline" when empty.
struct DeadlinePill: View {
    @Binding var date: Date?
    var compact = false
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: { label }
            .buttonStyle(.plain)
            .help(date == nil ? L10n.text("Add a deadline") : L10n.text("Change the deadline"))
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
                Text(compact ? Fmt.monthDay(date) : L10n.text("Due \(Fmt.monthDay(date)) · \(Self.relative(days))"))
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
        case ..<0: return L10n.text("\(-days) days overdue")
        case 0: return L10n.text("today")
        case 1: return L10n.text("tomorrow")
        default: return L10n.text("\(days) days left")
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
