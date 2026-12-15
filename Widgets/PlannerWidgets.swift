import WidgetKit
import SwiftUI
import EventKit
import AppIntents

// MARK: - Selected-day storage (used by both interactive widgets)

enum DaySelection {
    private static let key = "selectedDayTimestamp"

    static func current() -> Date? {
        let t = UserDefaults.standard.double(forKey: key)
        return t == 0 ? nil : Date(timeIntervalSince1970: t)
    }

    static func toggle(_ timestamp: Double) {
        let cal = mondayCalendar
        let tapped = cal.startOfDay(for: Date(timeIntervalSince1970: timestamp))
        if let cur = current(), cal.isDate(cur, inSameDayAs: tapped) {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(tapped.timeIntervalSince1970, forKey: key)
        }
    }
}

// MARK: - Intents (button taps)

struct RefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh"

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct SelectDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Select day"

    @Parameter(title: "Timestamp")
    var timestamp: Double

    init() {}

    init(timestamp: Double) {
        self.timestamp = timestamp
    }

    func perform() async throws -> some IntentResult {
        DaySelection.toggle(timestamp)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct RefreshButton: View {
    var body: some View {
        Button(intent: RefreshIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.ink)
                .frame(width: 22, height: 22)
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
    let location: String?
    let isAllDay: Bool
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
                    color: Color(cgColor: $0.calendar.cgColor),
                    location: $0.location,
                    isAllDay: $0.isAllDay
                )
            }
    }
}

var mondayCalendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.firstWeekday = 2 // Monday
    return c
}

func eventsOn(_ day: Date, from list: [CalEvent]) -> [CalEvent] {
    let cal = mondayCalendar
    let s = cal.startOfDay(for: day)
    let e = cal.date(byAdding: .day, value: 1, to: s)!
    return list.filter { $0.start < e && $0.end > s }
}

// MARK: - Shared timeline

struct DayEntry: TimelineEntry {
    let date: Date
    let selected: Date
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: .now, selected: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(makeEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let now = Date()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: now)!
        completion(Timeline(entries: [makeEntry()], policy: .after(next)))
    }

    private func makeEntry() -> DayEntry {
        let now = Date()
        return DayEntry(date: now, selected: DaySelection.current() ?? now)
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

// MARK: - Shared event details views

struct EventDetailRow: View {
    let event: CalEvent
    let titleLines: Int

    private var timeText: String {
        if event.isAllDay { return "All day" }
        let a = event.start.formatted(date: .omitted, time: .shortened)
        let b = event.end.formatted(date: .omitted, time: .shortened)
        return "\(a) - \(b)"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.color)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(titleLines)
                Label {
                    Text(timeText)
                } icon: {
                    Image(systemName: "clock")
                }
                .font(.system(size: 9))
                .foregroundStyle(Theme.subtle)
                if let loc = event.location, !loc.isEmpty {
                    Label {
                        Text(loc).lineLimit(1)
                    } icon: {
                        Image(systemName: "mappin")
                    }
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.subtle)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct DayDetails: View {
    let day: Date
    let events: [CalEvent]
    let maxShown: Int
    let titleLines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                RefreshButton()
            }
            if events.isEmpty {
                Text("No events")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.subtle)
            } else {
                ForEach(events.prefix(maxShown)) { ev in
                    EventDetailRow(event: ev, titleLines: titleLines)
                }
                if events.count > maxShown {
                    Text("+\(events.count - maxShown) more")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.subtle)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 1. Month + Agenda widget

struct MonthGrid: View {
    let monthStart: Date
    let today: Date
    let selected: Date
    let eventDays: Set<Int>

    private var cells: [Int?] {
        let cal = mondayCalendar
        let days = cal.range(of: .day, in: .month, for: monthStart)!.count
        let weekday = cal.component(.weekday, from: monthStart)
        let lead = (weekday + 5) % 7
        return Array(repeating: nil, count: lead) + (1...days).map { Optional($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(monthStart.formatted(.dateTime.month(.wide)))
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
                        let cal = mondayCalendar
                        let dayDate = cal.date(byAdding: .day, value: day - 1, to: monthStart)!
                        let isToday = cal.isDate(dayDate, inSameDayAs: today)
                        let isSelected = cal.isDate(dayDate, inSameDayAs: selected)

                        Button(intent: SelectDayIntent(timestamp: dayDate.timeIntervalSince1970)) {
                            VStack(spacing: 0) {
                                Text("\(day)")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(Theme.ink)
                                    .frame(width: 16, height: 16)
                                    .background(isToday ? Theme.todayPurple : .clear, in: Circle())
                                    .overlay(
                                        Circle().stroke(isSelected ? Theme.ink : Color.clear, lineWidth: 1.2)
                                    )
                                Circle()
                                    .fill(eventDays.contains(day) ? Theme.subtle.opacity(0.5) : .clear)
                                    .frame(width: 2, height: 2)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 18)
                    }
                }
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

        let selected = cal.isDate(entry.selected, equalTo: entry.date, toGranularity: .month)
            ? entry.selected : entry.date
        let dayEvents = eventsOn(selected, from: monthEvents)

        HStack(alignment: .top, spacing: 12) {
            MonthGrid(monthStart: monthStart, today: entry.date, selected: selected, eventDays: eventDays)
                .frame(maxWidth: .infinity)
            DayDetails(day: selected, events: dayEvents, maxShown: 2, titleLines: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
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
        .description("Month calendar. Tap a date to see its events.")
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

            Text("build 3")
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

    var body: some View {
        let cal = mondayCalendar
        let week = cal.dateInterval(of: .weekOfYear, for: entry.date)!
        let events = EventLoader.events(from: week.start, to: week.end)
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: week.start) }

        let selected = week.contains(entry.selected) ? entry.selected : entry.date
        let selectedEvents = eventsOn(selected, from: events)

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 3) {
                ForEach(days, id: \.self) { day in
                    let dayEvents = eventsOn(day, from: events)
                    let isToday = cal.isDate(day, inSameDayAs: entry.date)
                    let isSelected = cal.isDate(day, inSameDayAs: selected)

                    Button(intent: SelectDayIntent(timestamp: day.timeIntervalSince1970)) {
                        VStack(spacing: 2) {
                            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.subtle)
                            Text(day.formatted(.dateTime.day()))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(isToday ? .white : Theme.ink)
                                .frame(width: 22, height: 22)
                                .background(isToday ? Theme.todayDark : .clear, in: Circle())
                                .overlay(
                                    Circle().stroke(isSelected && !isToday ? Theme.ink : Color.clear, lineWidth: 1.2)
                                )
                            HStack(spacing: 2) {
                                ForEach(dayEvents.prefix(3)) { ev in
                                    Circle().fill(ev.color).frame(width: 5, height: 5)
                                }
                            }
                            .frame(height: 5)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }

            Rectangle()
                .fill(Theme.ink.opacity(0.12))
                .frame(height: 1)

            DayDetails(day: selected, events: selectedEvents, maxShown: 2, titleLines: 1)
                .frame(maxWidth: .infinity, alignment: .leading)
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
        .description("Seven-day strip. Tap a day to see its events.")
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
