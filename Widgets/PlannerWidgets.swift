
import WidgetKit
import SwiftUI
import EventKit
import AppIntents
import Foundation

// MARK: - Theme

enum Theme {
    static let ink = Color(red: 0.12, green: 0.10, blue: 0.09)
    static let subtle = Color(red: 0.35, green: 0.30, blue: 0.27)
    static let cardBg = Color(red: 0.96, green: 0.89, blue: 0.80)
    static let todayPurple = Color(red: 0.86, green: 0.58, blue: 0.96)
    static let todayDark = Color(white: 0.22)
}

var mondayCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = 2
    return calendar
}

// MARK: - Selected day

enum DaySelection {
    private static let key = "selectedDayTimestamp"

    static func current() -> Date? {
        let value = UserDefaults.standard.double(forKey: key)
        return value == 0 ? nil : Date(timeIntervalSince1970: value)
    }

    static func toggle(_ timestamp: Double) {
        let day = mondayCalendar.startOfDay(
            for: Date(timeIntervalSince1970: timestamp)
        )

        if let current = current(),
           mondayCalendar.isDate(current, inSameDayAs: day) {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(
                day.timeIntervalSince1970,
                forKey: key
            )
        }
    }
}

// MARK: - Refresh intent

struct RefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Planner"

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Select day intent

struct SelectDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Select Day"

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

// MARK: - Complete reminder intent

struct CompleteReminderIntent: AppIntent {
    static var title: LocalizedStringResource = "Complete Reminder"

    @Parameter(title: "Reminder ID")
    var reminderID: String

    init() {}

    init(reminderID: String) {
        self.reminderID = reminderID
    }

    func perform() async throws -> some IntentResult {
        let store = EKEventStore()

        guard let reminder = store.calendarItem(
            withIdentifier: reminderID
        ) as? EKReminder else {
            throw NSError(
                domain: "PlannerWidgets",
                code: 404,
                userInfo: [
                    NSLocalizedDescriptionKey: "Reminder not found."
                ]
            )
        }

        reminder.isCompleted = true
        reminder.completionDate = Date()

        try store.save(reminder, commit: true)

        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Refresh button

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

// MARK: - Calendar event model

struct CalEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let color: Color
    let location: String?
    let isAllDay: Bool
}

// MARK: - Calendar event loader

enum EventLoader {
    static let store = EKEventStore()

    static func events(from start: Date, to end: Date) -> [CalEvent] {
        let predicate = store.predicateForEvents(
            withStart: start,
            end: end,
            calendars: nil
        )

        return store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                CalEvent(
                    id: (event.eventIdentifier ?? UUID().uuidString)
                        + "\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "Untitled",
                    start: event.startDate,
                    end: event.endDate,
                    color: Color(cgColor: event.calendar.cgColor),
                    location: event.location,
                    isAllDay: event.isAllDay
                )
            }
    }
}

func eventsOn(_ day: Date, from events: [CalEvent]) -> [CalEvent] {
    let start = mondayCalendar.startOfDay(for: day)
    let end = mondayCalendar.date(
        byAdding: .day,
        value: 1,
        to: start
    )!

    return events.filter {
        $0.start < end && $0.end > start
    }
}

// MARK: - Calendar timeline

struct DayEntry: TimelineEntry {
    let date: Date
    let selected: Date
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: .now, selected: .now)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (DayEntry) -> Void
    ) {
        completion(makeEntry())
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<DayEntry>) -> Void
    ) {
        let next = Date().addingTimeInterval(900)

        completion(
            Timeline(
                entries: [makeEntry()],
                policy: .after(next)
            )
        )
    }

    private func makeEntry() -> DayEntry {
        let now = Date()

        return DayEntry(
            date: now,
            selected: DaySelection.current() ?? now
        )
    }
}

// MARK: - Event details

struct EventDetailRow: View {
    let event: CalEvent
    let titleLines: Int

    private var timeText: String {
        if event.isAllDay {
            return "All day"
        }

        let start = event.start.formatted(
            date: .omitted,
            time: .shortened
        )
        let end = event.end.formatted(
            date: .omitted,
            time: .shortened
        )

        return "\(start) - \(end)"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.color)
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(titleLines)

                Label(timeText, systemImage: "clock")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.subtle)

                if let location = event.location,
                   !location.isEmpty {
                    Label(location, systemImage: "mappin")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.subtle)
                        .lineLimit(1)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Calendar event shortcut

struct CalendarEventLink: View {
    let event: CalEvent

    var body: some View {
        if let url = URL(
            string: "calshow:\(event.start.timeIntervalSince1970)"
        ) {
            Link(destination: url) {
                EventDetailRow(event: event, titleLines: 2)
            }
            .buttonStyle(.plain)
        } else {
            EventDetailRow(event: event, titleLines: 2)
        }
    }
}

// MARK: - Day details

struct DayDetails: View {
    let day: Date
    let events: [CalEvent]
    let maxShown: Int
    let titleLines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(
                    day.formatted(
                        .dateTime.weekday(.abbreviated)
                            .day()
                            .month(.abbreviated)
                    )
                )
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
                ForEach(events.prefix(maxShown)) { event in
                    CalendarEventLink(event: event)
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

// MARK: - Month grid

struct MonthGrid: View {
    let monthStart: Date
    let today: Date
    let selected: Date
    let eventDays: Set<Int>

    private var cells: [Int?] {
        let calendar = mondayCalendar
        let count = calendar.range(
            of: .day,
            in: .month,
            for: monthStart
        )!.count

        let weekday = calendar.component(
            .weekday,
            from: monthStart
        )

        let leading = (weekday + 5) % 7

        return Array(repeating: nil, count: leading)
            + (1...count).map { Optional($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(monthStart.formatted(.dateTime.month(.wide)))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.ink)

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 0),
                    count: 7
                ),
                spacing: 1
            ) {
                ForEach(
                    Array("MTWTFSS".enumerated()),
                    id: \.offset
                ) { _, letter in
                    Text(String(letter))
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.subtle)
                }

                ForEach(
                    Array(cells.enumerated()),
                    id: \.offset
                ) { _, day in

                    if let day {
                        let calendar = mondayCalendar
                        let date = calendar.date(
                            byAdding: .day,
                            value: day - 1,
                            to: monthStart
                        )!

                        let isToday = calendar.isDate(
                            date,
                            inSameDayAs: today
                        )

                        let isSelected = calendar.isDate(
                            date,
                            inSameDayAs: selected
                        )

                        Button(
                            intent: SelectDayIntent(
                                timestamp: date.timeIntervalSince1970
                            )
                        ) {
                            VStack(spacing: 0) {
                                Text("\(day)")
                                    .font(
                                        .system(
                                            size: 9,
                                            weight: .semibold
                                        )
                                    )
                                    .foregroundStyle(Theme.ink)
                                    .frame(width: 16, height: 16)
                                    .background(
                                        isToday
                                            ? Theme.todayPurple
                                            : .clear,
                                        in: Circle()
                                    )
                                    .overlay {
                                        Circle()
                                            .stroke(
                                                isSelected
                                                    ? Theme.ink
                                                    : .clear,
                                                lineWidth: 1.2
                                            )
                                    }

                                Circle()
                                    .fill(
                                        eventDays.contains(day)
                                            ? Theme.subtle.opacity(0.5)
                                            : .clear
                                    )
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

// MARK: - Month + Agenda

struct MonthAgendaView: View {
    let entry: DayEntry

    var body: some View {
        let calendar = mondayCalendar

        let monthStart = calendar.date(
            from: calendar.dateComponents(
                [.year, .month],
                from: entry.date
            )
        )!

        let monthEnd = calendar.date(
            byAdding: .month,
            value: 1,
            to: monthStart
        )!

        let events = EventLoader.events(
            from: monthStart,
            to: monthEnd
        )

        let eventDays = Set(
            events.map {
                calendar.component(.day, from: $0.start)
            }
        )

        let selected = calendar.isDate(
            entry.selected,
            equalTo: entry.date,
            toGranularity: .month
        ) ? entry.selected : entry.date

        HStack(alignment: .top, spacing: 12) {
            MonthGrid(
                monthStart: monthStart,
                today: entry.date,
                selected: selected,
                eventDays: eventDays
            )
            .frame(maxWidth: .infinity)

            DayDetails(
                day: selected,
                events: eventsOn(selected, from: events),
                maxShown: 2,
                titleLines: 2
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

struct MonthAgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "MonthAgendaWidget",
            provider: DayProvider()
        ) { entry in
            MonthAgendaView(entry: entry)
        }
        .configurationDisplayName("Month + Agenda")
        .description("Month calendar. Tap a date to see its events.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Large Month + Agenda

struct LargeMonthAgendaView: View {
    let entry: DayEntry

    var body: some View {
        let calendar = mondayCalendar

        let monthStart = calendar.date(
            from: calendar.dateComponents(
                [.year, .month],
                from: entry.date
            )
        )!

        let monthEnd = calendar.date(
            byAdding: .month,
            value: 1,
            to: monthStart
        )!

        let events = EventLoader.events(
            from: monthStart,
            to: monthEnd
        )

        let selected = calendar.isDate(
            entry.selected,
            equalTo: entry.date,
            toGranularity: .month
        ) ? entry.selected : entry.date

        VStack(alignment: .leading, spacing: 9) {
            Text(monthStart.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(Theme.ink)

            MonthGrid(
                monthStart: monthStart,
                today: entry.date,
                selected: selected,
                eventDays: Set(
                    events.map {
                        calendar.component(.day, from: $0.start)
                    }
                )
            )

            Rectangle()
                .fill(Theme.ink.opacity(0.15))
                .frame(height: 1)

            Text("AGENDA")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.subtle)

            if eventsOn(selected, from: events).isEmpty {
                Text("No events for this day")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.subtle)
            } else {
                ForEach(
                    eventsOn(selected, from: events).prefix(5)
                ) { event in
                    CalendarEventLink(event: event)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

struct LargeMonthAgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "LargeMonthAgendaWidget",
            provider: DayProvider()
        ) { entry in
            LargeMonthAgendaView(entry: entry)
        }
        .configurationDisplayName("Large Month + Agenda")
        .description("A larger monthly calendar and daily agenda.")
        .supportedFamilies([.systemLarge])
    }
}

// MARK: - Year progress

struct YearProgressView: View {
    let entry: DayEntry

    var body: some View {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: entry.date)

        let day = calendar.ordinality(
            of: .day,
            in: .year,
            for: entry.date
        ) ?? 1

        let total = calendar.range(
            of: .day,
            in: .year,
            for: entry.date
        )?.count ?? 365

        let progress = Double(day) / Double(total)
        let percent = Int((progress * 100).rounded())
        let left = total - day

        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("\(year)")
                    .font(.system(size: 22, weight: .bold))

                Spacer()

                Text("\(percent)%")
                    .font(.system(size: 22, weight: .bold))
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.ink.opacity(0.15))

                    Capsule()
                        .fill(Theme.ink)
                        .frame(width: geometry.size.width * progress)
                }
            }
            .frame(height: 5)

            HStack {
                Text("\(percent)% of this year has passed")
                Spacer()
                Text("\(left) days left")
            }
            .font(.system(size: 10))

            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.ink)
        .padding(10)
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

struct YearProgressWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "YearProgressWidget",
            provider: DayProvider()
        ) { entry in
            YearProgressView(entry: entry)
        }
        .configurationDisplayName("Year Progress")
        .description("See how much of the year has passed.")
        .supportedFamilies([.systemMedium, .systemSmall])
    }
}

// MARK: - Week strip

struct WeekStripView: View {
    let entry: DayEntry

    var body: some View {
        let calendar = mondayCalendar
        let week = calendar.dateInterval(
            of: .weekOfYear,
            for: entry.date
        )!

        let events = EventLoader.events(
            from: week.start,
            to: week.end
        )

        let days = (0..<7).compactMap {
            calendar.date(
                byAdding: .day,
                value: $0,
                to: week.start
            )
        }

        let selected = week.contains(entry.selected)
            ? entry.selected
            : entry.date

        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 3) {
                ForEach(days, id: \.self) { day in
                    let dayEvents = eventsOn(day, from: events)
                    let isToday = calendar.isDate(
                        day,
                        inSameDayAs: entry.date
                    )
                    let isSelected = calendar.isDate(
                        day,
                        inSameDayAs: selected
                    )

                    Button(
                        intent: SelectDayIntent(
                            timestamp: day.timeIntervalSince1970
                        )
                    ) {
                        VStack(spacing: 2) {
                            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.subtle)

                            Text(day.formatted(.dateTime.day()))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(
                                    isToday ? .white : Theme.ink
                                )
                                .frame(width: 22, height: 22)
                                .background(
                                    isToday ? Theme.todayDark : .clear,
                                    in: Circle()
                                )
                                .overlay {
                                    Circle().stroke(
                                        isSelected && !isToday
                                            ? Theme.ink
                                            : .clear,
                                        lineWidth: 1.2
                                    )
                                }

                            HStack(spacing: 2) {
                                ForEach(dayEvents.prefix(3)) { event in
                                    Circle()
                                        .fill(event.color)
                                        .frame(width: 5, height: 5)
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

            DayDetails(
                day: selected,
                events: eventsOn(selected, from: events),
                maxShown: 2,
                titleLines: 1
            )
        }
        .padding(8)
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

struct WeekStripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "WeekStripWidget",
            provider: DayProvider()
        ) { entry in
            WeekStripView(entry: entry)
        }
        .configurationDisplayName("Week Strip")
        .description("Seven-day calendar with daily events.")
        .supportedFamilies([.systemMedium])
    }
}


// MARK: - Countdown configuration

struct CountdownConfiguration: WidgetConfigurationIntent {

    static var title: LocalizedStringResource = "Countdown Settings"

    static var description = IntentDescription(
        "Choose a title and target date for your countdown."
    )

    @Parameter(
        title: "Countdown title",
        default: "My Deadline"
    )
    var countdownTitle: String

    @Parameter(
        title: "Target date",
        default: Date()
    )
    var targetDate: Date

    static var parameterSummary: some ParameterSummary {
        Summary {
            \.$countdownTitle
            \.$targetDate
        }
    }

    init() {
        countdownTitle = "My Deadline"
        targetDate = Calendar.current.date(
            byAdding: .day,
            value: 30,
            to: Date()
        ) ?? Date()
    }
}


// MARK: - Countdown entry

struct CountdownEntry: TimelineEntry {
    let date: Date
    let title: String
    let targetDate: Date
}

// MARK: - Countdown provider

struct CountdownProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CountdownEntry {
        CountdownEntry(
            date: .now,
            title: "My Deadline",
            targetDate: Date().addingTimeInterval(30 * 86400)
        )
    }

    func snapshot(
        for configuration: CountdownConfiguration,
        in context: Context
    ) async -> CountdownEntry {
        makeEntry(configuration)
    }

    func timeline(
        for configuration: CountdownConfiguration,
        in context: Context
    ) async -> Timeline<CountdownEntry> {
        let entry = makeEntry(configuration)

        return Timeline(
            entries: [entry],
            policy: .after(Date().addingTimeInterval(3600))
        )
    }

    private func makeEntry(
        _ configuration: CountdownConfiguration
    ) -> CountdownEntry {
        CountdownEntry(
            date: .now,
            title: configuration.countdownTitle,
            targetDate: configuration.targetDate
        )
    }
}

// MARK: - Countdown view

struct CountdownView: View {
    let entry: CountdownEntry

    @Environment(\.widgetFamily) private var family

    private var daysRemaining: Int {
        let calendar = Calendar.current

        return calendar.dateComponents(
            [
                .day
            ],
            from: calendar.startOfDay(for: entry.date),
            to: calendar.startOfDay(for: entry.targetDate)
        ).day ?? 0
    }

    private var status: String {
        if daysRemaining < 0 {
            return "Date passed"
        }

        if daysRemaining == 0 {
            return "Today!"
        }

        if daysRemaining == 1 {
            return "1 day left"
        }

        return "\(daysRemaining) days left"
    }

    @ViewBuilder
    var body: some View {
        switch family {
        case .accessoryInline:
            Text("\(entry.title): \(status)")

        case .accessoryCircular:
            VStack(spacing: 1) {
                Text("\(max(daysRemaining, 0))")
                    .font(.system(size: 23, weight: .bold))
                Text("DAYS")
                    .font(.system(size: 9, weight: .bold))
            }

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(.headline)
                    .lineLimit(1)

                Text(status)
                    .font(.title3.bold())

                Text(entry.targetDate.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
            }

        default:
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.subtle)
                    .lineLimit(1)

                Text("\(max(daysRemaining, 0))")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundStyle(Theme.ink)

                Text(status)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.subtle)

                Spacer(minLength: 0)

                Text(entry.targetDate.formatted(date: .long, time: .omitted))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.subtle)
            }
            .padding(12)
            .containerBackground(Theme.cardBg, for: .widget)
        }
    }
}

// MARK: - Countdown widget

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "CountdownWidget",
            intent: CountdownConfiguration.self,
            provider: CountdownProvider()
        ) { entry in
            CountdownView(entry: entry)
        }
        .configurationDisplayName("Countdown")
        .description("Count down to an important date.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryInline,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}

// MARK: - Lock Screen calendar

struct LockScreenCalendarView: View {
    let entry: DayEntry

    @Environment(\.widgetFamily) private var family

    @ViewBuilder
    var body: some View {
        switch family {
        case .accessoryInline:
            Text(
                entry.date.formatted(
                    .dateTime.weekday(.abbreviated)
                        .month(.abbreviated)
                        .day()
                )
            )

        case .accessoryCircular:
            VStack(spacing: 1) {
                Text(entry.date.formatted(.dateTime.month(.abbreviated)))
                    .font(.system(size: 9, weight: .bold))

                Text(entry.date.formatted(.dateTime.day()))
                    .font(.system(size: 23, weight: .bold))
            }

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.date.formatted(.dateTime.weekday(.wide)))
                    .font(.headline)

                Text(entry.date.formatted(.dateTime.day().month(.wide)))
                    .font(.title2.bold())

                Text(entry.date.formatted(.dateTime.year()))
                    .font(.caption)
            }

        default:
            EmptyView()
        }
    }
}

struct LockScreenCalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "LockScreenCalendarWidget",
            provider: DayProvider()
        ) { entry in
            LockScreenCalendarView(entry: entry)
        }
        .configurationDisplayName("Lock Screen Calendar")
        .description("See today's date on your Lock Screen.")
        .supportedFamilies([
            .accessoryInline,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}

// MARK: - Lock Screen year progress

struct LockScreenYearProgressView: View {
    let entry: DayEntry

    @Environment(\.widgetFamily) private var family

    private var progress: Double {
        let calendar = Calendar.current

        let day = calendar.ordinality(
            of: .day,
            in: .year,
            for: entry.date
        ) ?? 1

        let total = calendar.range(
            of: .day,
            in: .year,
            for: entry.date
        )?.count ?? 365

        return Double(day) / Double(total)
    }

    @ViewBuilder
    var body: some View {
        let percent = Int((progress * 100).rounded())

        switch family {
        case .accessoryInline:
            Text("Year \(percent)% complete")

        case .accessoryCircular:
            Gauge(value: progress) {
                Text("YEAR")
            } currentValueLabel: {
                Text("\(percent)%")
                    .font(.system(size: 12, weight: .bold))
            }
            .gaugeStyle(.accessoryCircular)

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 4) {
                Text("YEAR PROGRESS")
                    .font(.caption2.bold())

                Text("\(percent)% complete")
                    .font(.headline)

                ProgressView(value: progress)
            }

        default:
            EmptyView()
        }
    }
}

struct LockScreenYearWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "LockScreenYearWidget",
            provider: DayProvider()
        ) { entry in
            LockScreenYearProgressView(entry: entry)
        }
        .configurationDisplayName("Lock Screen Year Progress")
        .description("Track your yearly progress.")
        .supportedFamilies([
            .accessoryInline,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}

// MARK: - Reminders model

struct PlannerReminder: Identifiable {
    let id: String
    let title: String
    let dueDate: Date?
}

// MARK: - Reminders entry

struct ReminderEntry: TimelineEntry {
    let date: Date
    let reminders: [PlannerReminder]
}

// MARK: - Reminders provider

struct ReminderProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReminderEntry {
        ReminderEntry(date: .now, reminders: [])
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (ReminderEntry) -> Void
    ) {
        loadReminders { reminders in
            completion(
                ReminderEntry(date: .now, reminders: reminders)
            )
        }
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<ReminderEntry>) -> Void
    ) {
        loadReminders { reminders in
            let entry = ReminderEntry(
                date: .now,
                reminders: reminders
            )

            completion(
                Timeline(
                    entries: [entry],
                    policy: .after(Date().addingTimeInterval(900))
                )
            )
        }
    }

    private func loadReminders(
        completion: @escaping ([PlannerReminder]) -> Void
    ) {
        let store = EKEventStore()
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())

        let end = calendar.date(
            byAdding: .day,
            value: 1,
            to: start
        )!

        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil,
            ending: end,
            calendars: nil
        )

        store.fetchReminders(matching: predicate) { reminders in
            let items = (reminders ?? []).compactMap { reminder
                -> PlannerReminder? in

                guard let components = reminder.dueDateComponents,
                      let due = calendar.date(from: components),
                      due >= start,
                      due < end else {
                    return nil
                }

                return PlannerReminder(
                    id: reminder.calendarItemIdentifier,
                    title: reminder.title ?? "Untitled reminder",
                    dueDate: due
                )
            }

            completion(items)
        }
    }
}

// MARK: - Reminders view

struct RemindersView: View {
    let entry: ReminderEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        let limit = family == .systemSmall ? 3 : 5

        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Today's Tasks")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.ink)

                Spacer()

                Text("\(entry.reminders.count)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.subtle)

                RefreshButton()
            }

            if entry.reminders.isEmpty {
                Spacer()

                Text("No reminders due today")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.subtle)

                Spacer()
            } else {
                ForEach(entry.reminders.prefix(limit)) { reminder in
                    HStack(spacing: 7) {
                        Button(
                            intent: CompleteReminderIntent(
                                reminderID: reminder.id
                            )
                        ) {
                            Image(systemName: "circle")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.subtle)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(reminder.title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)

                            if let due = reminder.dueDate {
                                Text(
                                    due.formatted(
                                        date: .omitted,
                                        time: .shortened
                                    )
                                )
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.subtle)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                }

                if entry.reminders.count > limit {
                    Text("+\(entry.reminders.count - limit) more tasks")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.subtle)
                }

                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

// MARK: - Reminders widget

struct RemindersWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "RemindersWidget",
            provider: ReminderProvider()
        ) { entry in
            RemindersView(entry: entry)
        }
        .configurationDisplayName("Today's Reminders")
        .description("View and complete today's reminders.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium
        ])
    }
}

// MARK: - Next event entry

struct NextEventEntry: TimelineEntry {
    let date: Date
    let event: CalEvent?
}

// MARK: - Next event provider

struct NextEventProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextEventEntry {
        NextEventEntry(date: .now, event: nil)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (NextEventEntry) -> Void
    ) {
        completion(makeEntry())
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<NextEventEntry>) -> Void
    ) {
        completion(
            Timeline(
                entries: [makeEntry()],
                policy: .after(Date().addingTimeInterval(900))
            )
        )
    }

    private func makeEntry() -> NextEventEntry {
        let now = Date()

        let end = Calendar.current.date(
            byAdding: .day,
            value: 30,
            to: now
        )!

        let event = EventLoader.events(
            from: now,
            to: end
        ).first

        return NextEventEntry(date: now, event: event)
    }
}

// MARK: - Next event view

struct NextEventView: View {
    let entry: NextEventEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NEXT EVENT")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.subtle)

            if let event = entry.event {
                Text(event.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)

                Text(
                    event.start.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
                )
                .font(.system(size: 12))
                .foregroundStyle(Theme.subtle)

                Spacer(minLength: 0)

                CalendarEventLink(event: event)
            } else {
                Text("No upcoming events")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)

                Spacer()
            }
        }
        .padding(12)
        .containerBackground(Theme.cardBg, for: .widget)
    }
}

// MARK: - Next event widget

struct NextEventWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "NextEventWidget",
            provider: NextEventProvider()
        ) { entry in
            NextEventView(entry: entry)
        }
        .configurationDisplayName("Next Event")
        .description("See your next upcoming calendar event.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium
        ])
    }
}

// MARK: - Widget bundle

@main
struct PlannerWidgetBundle: WidgetBundle {
    var body: some Widget {
        MonthAgendaWidget()
        LargeMonthAgendaWidget()
        YearProgressWidget()
        WeekStripWidget()
        CountdownWidget()
        LockScreenCalendarWidget()
        LockScreenYearWidget()
        RemindersWidget()
        NextEventWidget()
    }
}
