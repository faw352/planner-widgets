import WidgetKit
import SwiftUI
import EventKit
import AppIntents

// MARK: - Refresh button

struct RefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh"

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct RefreshButton: View {
    var body: some View {
        Button(intent: RefreshIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.ink)
                .frame(width: 26, height: 26)
                .background(Theme.ink.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Model & event loading

struct CalEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let color: Color
}

enum EventLoader {
    static let store = EKEventStore()

    static func events(from: Date, to: Date) -> [CalEvent] {
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        return store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map {
                CalEvent(
                    id: ($0.eventIdentifier ?? UUID().uuidString) + "\($0.startDate.timeIntervalSince1970)",
                    title: $0.title ?? "Untitled",
                    start: $0.startDate,
                    end: $0.endDate,
                    color: Color(cgColor: $0.calendar.cgColor)
                )
            }
    }
}

var mondayCalendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.firstWeekday = 2 // Monday
    return c
}

// MARK: - Shared timeline

struct DayEntry: TimelineEntry { let date: Date }

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { DayEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(DayEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let now = Date()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: now)!
        completion(Timeline(entries: [DayEntry(date: now)], policy: .after(next)))
    }
}

// MARK: - Theme

enum Theme {
    static let ink = Color(red: 0.12, green: 0.10, blue: 0.09)
    static let subtle = Color(red: 0.35, green: 0.30, blue: 0.27)
    static let cardBg = Color(red: 0.96, green: 0.89, blue: 0.80)
    static let todayPurple = Color(red: 0.86, green: 0.58, blue: 0.96)
    static let todayDark = Color(white: 0.22)
}

// MARK: - 1. Month + Agenda widget

struct MonthGrid: View {
    let date: Date
    let eventDays: Set<Int>

    private var cells: [Int?] {
        let cal = mondayCalendar
        let start = cal.date(from: cal.dateComponents([.year, .month], from: date))!
        let days = cal.range(of: .day, in: .month, for: start)!.count
        let weekday = cal.component(.weekday, from: start)
        let lead = (weekday + 5) % 7
        return Array(repeating: nil, count: lead) + (1...days).map { Optional($0) }
    }

    var body: some View {
        let today = mondayCalendar.component(.day, from: date)
        VStack(alignment: .leading, spacing: 3) {
            Text(date.formatted(.dateTime.month(.wide)))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.ink)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 1) {
                ForEach(Array("MTWTFSS".enumerated()), id: \.offset) { _, letter in
                    Text(String(letter))
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.subtle)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        VStack(spacing: 0) {
                            Text("\(day)")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .frame(width: 16, height: 16)
                                .background(day == today ? Theme.todayPurple : .clear, in: Circle())
                            Circle()
                                .fill(eventDays.contains(day) ? Theme.subtle.opacity(0.5) : .clear)
                                .frame(width: 2, height: 2)
                        }
                    } else {
                        Color.clear.frame(height: 18)
                    }
                }
            }
        }
    }
}

struct AgendaRow: View {
    let event: CalEvent

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.color)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Label {
                    Text("\(event.start.formatted(date: .omitted, time: .shortened)) - \(event.end.formatted(date: .omitted, time: .shortened))")
                } icon: {
                    Image(systemName: "clock")
                }
                .font(.system(size: 9))
                .foregroundStyle(Theme.subtle)
            }
        }
    }
}

struct MonthAgendaView: View {
    let entry: DayEntry

    var body: some View {
        let cal = mondayCalendar
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: entry.date))!
        let monthEnd = cal.date(byAdding: .month, value: 1, to: monthStart)!
        let monthEvents = EventLoader.events(from: monthStart, to: monthEnd)
        let eventDays = Set(monthEvents.map { cal.component(.day, from: $0.start) })

        let dayStart = cal.startOfDay(for: entry.date)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
        let today = monthEvents.filter { $0.start < dayEnd && $0.end > dayStart }.prefix(4)

        HStack(alignment: .top, spacing: 12) {
            MonthGrid(date: entry.date, eventDays: eventDays)
                .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                if today.isEmpty {
                    Text("No events today")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.subtle)
                }
                ForEach(today) { AgendaRow(event: $0) }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .bottomTrailing) {
            RefreshButton()
        }
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

struct MonthAgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MonthAgendaWidget", provider: DayProvider()) {
            MonthAgendaView(entry: $0)
        }
        .configurationDisplayName("Month + Agenda")
        .description("Month calendar with today's events.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 2. Year progress widget

struct YearProgressView: View {
    let entry: DayEntry

    var body: some View {
        let cal = Calendar.current
        let year = cal.component(.year, from: entry.date)
        let dayOfYear = cal.ordinality(of: .day, in: .year, for: entry.date) ?? 1
        let total = cal.range(of: .day, in: .year, for: entry.date)?.count ?? 365
        let progress = Double(dayOfYear) / Double(total)
        let percent = Int((progress * 100).rounded())
        let left = total - dayOfYear

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(year)).font(.system(size: 22, weight: .bold))
                Spacer()
                Text("\(percent)%").font(.system(size: 22, weight: .bold))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.ink.opacity(0.15))
                    Capsule().fill(Theme.ink).frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 4)
            HStack {
                Text("\(percent)% of this year has passed")
                Spacer()
                Text("\(left) days left")
            }
            .font(.system(size: 11))

            Text("build 2")
                .font(.system(size: 8))
                .foregroundStyle(Theme.subtle)
        }
        .foregroundStyle(Theme.ink)
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

struct YearProgressWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "YearProgressWidget", provider: DayProvider()) {
            YearProgressView(entry: $0)
        }
        .configurationDisplayName("Year Progress")
        .description("How much of the year has passed.")
        .supportedFamilies([.systemMedium, .systemSmall])
    }
}

// MARK: - 3. Week strip widget

struct WeekStripView: View {
    let entry: DayEntry
    private let maxChips = 3

    var body: some View {
        let cal = mondayCalendar
        let week = cal.dateInterval(of: .weekOfYear, for: entry.date)!
        let events = EventLoader.events(from: week.start, to: week.end)
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: week.start) }

        HStack(alignment: .top, spacing: 3) {
            ForEach(days, id: \.self) { day in
                let dayStart = cal.startOfDay(for: day)
                let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
                let dayEvents = events.filter { $0.start < dayEnd && $0.end > dayStart }
                let isToday = cal.isDate(day, inSameDayAs: entry.date)

                VStack(spacing: 3) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.subtle)
                    Text(day.formatted(.dateTime.day()))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(isToday ? .white : Theme.ink)
                        .frame(width: 22, height: 22)
                        .background(isToday ? Theme.todayDark : .clear, in: Circle())

                    ForEach(dayEvents.prefix(maxChips)) { ev in
                        HStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(ev.color)
                                .frame(width: 2, height: 12)
                            Text(ev.title)
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity)
                        .background(ev.color.opacity(0.75), in: RoundedRectangle(cornerRadius: 3))
                    }
                    if dayEvents.count > maxChips {
                        Text("+\(dayEvents.count - maxChips)")
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.subtle)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            RefreshButton()
        }
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

struct WeekStripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeekStripWidget", provider: DayProvider()) {
            WeekStripView(entry: $0)
        }
        .configurationDisplayName("Week Strip")
        .description("Seven-day strip with colored event chips.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Bundle entry point

@main
struct PlannerWidgetBundle: WidgetBundle {
    var body: some Widget {
        MonthAgendaWidget()
        YearProgressWidget()
        WeekStripWidget()
    }
}
