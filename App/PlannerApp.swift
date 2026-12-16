

import SwiftUI
import EventKit
import WidgetKit
import Combine

// MARK: - App Theme

enum PlannerTheme {
    static let background = Color(red: 0.98, green: 0.94, blue: 0.91)
    static let card = Color(red: 1.00, green: 0.97, blue: 0.94)
    static let purple = Color(red: 0.47, green: 0.25, blue: 0.57)
    static let lightPurple = Color(red: 0.91, green: 0.83, blue: 0.92)
    static let brown = Color(red: 0.22, green: 0.15, blue: 0.18)
    static let muted = Color(red: 0.55, green: 0.47, blue: 0.48)
    static let gold = Color(red: 0.83, green: 0.59, blue: 0.30)
}

// MARK: - Data Models

struct PlannerEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
}

struct PlannerTask: Identifiable {
    let id: String
    let title: String
    let dueDate: Date?
}

// MARK: - Planner Data

@MainActor
final class PlannerStore: ObservableObject {
    @Published var events: [PlannerEvent] = []
    @Published var tasks: [PlannerTask] = []

    @Published var calendarStatus = "Not requested yet"
    @Published var remindersStatus = "Not requested yet"

    private let store = EKEventStore()

    init() {
        refreshStatuses()
    }

    func refreshStatuses() {
        let calendar = EKEventStore.authorizationStatus(for: .event)
        let reminders = EKEventStore.authorizationStatus(for: .reminder)

        calendarStatus = accessText(calendar)
        remindersStatus = accessText(reminders)
    }

    private func accessText(_ status: EKAuthorizationStatus) -> String {
        if #available(iOS 17.0, *) {
            if status == .fullAccess {
                return "Access granted"
            }
        } else if status == .authorized {
            return "Access granted"
        }

        switch status {
        case .denied:
            return "Access denied"
        case .restricted:
            return "Access restricted"
        case .notDetermined:
            return "Not requested yet"
        default:
            return "Limited or unavailable"
        }
    }

    func requestCalendarAccess() async {
        do {
            let granted: Bool

            if #available(iOS 17.0, *) {
                granted = try await store.requestFullAccessToEvents()
            } else {
                granted = try await store.requestAccess(to: .event)
            }

            refreshStatuses()

            if granted {
                loadEvents()
            }

            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            calendarStatus = "Could not request access"
        }
    }

    func requestRemindersAccess() async {
        do {
            let granted: Bool

            if #available(iOS 17.0, *) {
                granted = try await store.requestFullAccessToReminders()
            } else {
                granted = try await store.requestAccess(to: .reminder)
            }

            refreshStatuses()

            if granted {
                loadTasks()
            }

            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            remindersStatus = "Could not request access"
        }
    }

    func refreshData() {
        refreshStatuses()
        loadEvents()
        loadTasks()
    }

    func loadEvents() {
        guard calendarStatus == "Access granted" else {
            events = []
            return
        }

        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 1, to: start)!

        let predicate = store.predicateForEvents(
            withStart: start,
            end: end,
            calendars: nil
        )

        events = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map {
                PlannerEvent(
                    id: $0.eventIdentifier ?? UUID().uuidString,
                    title: $0.title ?? "Untitled event",
                    start: $0.startDate,
                    end: $0.endDate
                )
            }
    }

    func loadTasks() {
        guard remindersStatus == "Access granted" else {
            tasks = []
            return
        }

        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 1, to: start)!

        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil,
            ending: end,
            calendars: nil
        )

        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let result = (reminders ?? []).compactMap { reminder -> PlannerTask? in
                guard let components = reminder.dueDateComponents,
                      let due = calendar.date(from: components),
                      due >= start,
                      due < end else {
                    return nil
                }

                return PlannerTask(
                    id: reminder.calendarItemIdentifier,
                    title: reminder.title ?? "Untitled task",
                    dueDate: due
                )
            }

            Task { @MainActor in
                self?.tasks = result
            }
        }
    }

    func completeTask(_ task: PlannerTask) {
        guard let reminder = store.calendarItem(
            withIdentifier: task.id
        ) as? EKReminder else {
            return
        }

        reminder.isCompleted = true
        reminder.completionDate = Date()

        do {
            try store.save(reminder, commit: true)
            loadTasks()
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            print("Could not complete reminder: \(error)")
        }
    }
}

// MARK: - App Entry

@main
struct PlannerApp: App {
    @StateObject private var planner = PlannerStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(planner)
                .preferredColorScheme(.light)
        }
    }
}

// MARK: - Main Navigation

struct ContentView: View {
    @EnvironmentObject var planner: PlannerStore

    var body: some View {
        TabView {
            HomeView()
                .tabItem {
                    Label("Home", systemImage: "house.fill")
                }

            CalendarScreen()
                .tabItem {
                    Label("Calendar", systemImage: "calendar")
                }

            TasksScreen()
                .tabItem {
                    Label("Tasks", systemImage: "checkmark.circle")
                }

            ProgressScreen()
                .tabItem {
                    Label("Progress", systemImage: "chart.bar.fill")
                }

            SettingsScreen()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
        }
        .tint(PlannerTheme.purple)
        .onAppear {
            planner.refreshData()
        }
    }
}

// MARK: - Home Dashboard

struct HomeView: View {
    @EnvironmentObject var planner: PlannerStore

    private var dateText: String {
        Date.now.formatted(
            .dateTime.weekday(.wide).day().month(.wide).year()
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {

                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Planner Widgets")
                                .font(.system(size: 25, weight: .bold))
                                .foregroundStyle(PlannerTheme.brown)

                            Text(dateText)
                                .font(.subheadline)
                                .foregroundStyle(PlannerTheme.muted)
                        }

                        Spacer()

                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 25))
                            .foregroundStyle(PlannerTheme.purple)
                            .padding(13)
                            .background(
                                PlannerTheme.lightPurple,
                                in: RoundedRectangle(cornerRadius: 16)
                            )
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("Good morning!")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(PlannerTheme.brown)

                        Text("Let's make today productive.")
                            .font(.system(size: 15))
                            .foregroundStyle(PlannerTheme.muted)
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "calendar")
                            .foregroundStyle(PlannerTheme.purple)

                        Text("Your day at a glance")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PlannerTheme.brown)

                        Spacer()

                        Image(systemName: "chevron.right")
                            .foregroundStyle(PlannerTheme.muted)
                    }
                    .padding(15)
                    .background(
                        PlannerTheme.card,
                        in: RoundedRectangle(cornerRadius: 17)
                    )

                    SectionHeading(title: "Today's Schedule")

                    VStack(spacing: 0) {
                        if planner.calendarStatus != "Access granted" {
                            EmptyAccessView(
                                message: "Allow Calendar access to see your events."
                            )
                        } else if planner.events.isEmpty {
                            EmptyMessage(
                                icon: "calendar",
                                message: "No events scheduled for today."
                            )
                        } else {
                            ForEach(planner.events.prefix(4)) { event in
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(PlannerTheme.purple)
                                        .frame(width: 4, height: 42)

                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(event.title)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(PlannerTheme.brown)

                                        Text(event.start.formatted(date: .omitted, time: .shortened))
                                            .font(.system(size: 12))
                                            .foregroundStyle(PlannerTheme.muted)
                                    }

                                    Spacer()
                                }
                                .padding(13)

                                if event.id != planner.events.prefix(4).last?.id {
                                    Divider().padding(.leading, 28)
                                }
                            }
                        }
                    }
                    .background(
                        PlannerTheme.card,
                        in: RoundedRectangle(cornerRadius: 18)
                    )

                    SectionHeading(title: "Today's Tasks")

                    VStack(spacing: 0) {
                        if planner.remindersStatus != "Access granted" {
                            EmptyAccessView(
                                message: "Allow Reminders access to see your tasks."
                            )
                        } else if planner.tasks.isEmpty {
                            EmptyMessage(
                                icon: "checkmark.circle",
                                message: "No reminders due today. Enjoy your free time!"
                            )
                        } else {
                            ForEach(planner.tasks.prefix(4)) { task in
                                HStack(spacing: 11) {
                                    Button {
                                        planner.completeTask(task)
                                    } label: {
                                        Image(systemName: "circle")
                                            .font(.system(size: 20))
                                            .foregroundStyle(PlannerTheme.purple)
                                    }

                                    Text(task.title)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(PlannerTheme.brown)

                                    Spacer()
                                }
                                .padding(13)

                                if task.id != planner.tasks.prefix(4).last?.id {
                                    Divider().padding(.leading, 42)
                                }
                            }
                        }
                    }
                    .background(
                        PlannerTheme.card,
                        in: RoundedRectangle(cornerRadius: 18)
                    )

                    SectionHeading(title: "Your Progress")

                    HStack(spacing: 12) {
                        ProgressCard(
                            title: "Year Progress",
                            value: yearProgress,
                            detail: "\(yearProgress)% completed",
                            icon: "chart.pie.fill"
                        )

                        ProgressCard(
                            title: "Countdown",
                            value: nil,
                            detail: "Your important dates",
                            icon: "hourglass"
                        )
                    }

                    Button {
                        planner.refreshData()
                    } label: {
                        Label("Refresh your planner", systemImage: "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PlannerTheme.purple)
                            .frame(maxWidth: .infinity)
                            .padding(14)
                            .background(
                                PlannerTheme.lightPurple.opacity(0.55),
                                in: RoundedRectangle(cornerRadius: 15)
                            )
                    }
                }
                .padding(18)
            }
            .background(PlannerTheme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var yearProgress: Int {
        let calendar = Calendar.current
        let day = calendar.ordinality(of: .day, in: .year, for: Date()) ?? 1
        let total = calendar.range(of: .day, in: .year, for: Date())?.count ?? 365
        return Int((Double(day) / Double(total) * 100).rounded())
    }
}

// MARK: - Reusable Components

struct SectionHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(PlannerTheme.brown)
    }
}

struct EmptyMessage: View {
    let icon: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 23))
                .foregroundStyle(PlannerTheme.purple)

            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(PlannerTheme.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
    }
}

struct EmptyAccessView: View {
    let message: String

    var body: some View {
        EmptyMessage(icon: "lock.open", message: message)
    }
}

struct ProgressCard: View {
    let title: String
    let value: Int?
    let detail: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundStyle(PlannerTheme.purple)

            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(PlannerTheme.brown)

            if let value {
                Text("\(value)%")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(PlannerTheme.purple)

                ProgressView(value: Double(value), total: 100)
                    .tint(PlannerTheme.purple)
            }

            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(PlannerTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            PlannerTheme.card,
            in: RoundedRectangle(cornerRadius: 18)
        )
    }
}

// MARK: - Calendar Screen

struct CalendarScreen: View {
    @EnvironmentObject var planner: PlannerStore

    var body: some View {
        NavigationStack {
            List {
                Section("Today's Events") {
                    if planner.events.isEmpty {
                        Text("No events available.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(planner.events) { event in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(event.title)
                                    .fontWeight(.semibold)

                                Text(event.start.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PlannerTheme.background)
            .navigationTitle("Calendar")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        planner.refreshData()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }
}

// MARK: - Tasks Screen

struct TasksScreen: View {
    @EnvironmentObject var planner: PlannerStore

    var body: some View {
        NavigationStack {
            List {
                Section("Today's Tasks") {
                    if planner.tasks.isEmpty {
                        Text("No reminders due today.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(planner.tasks) { task in
                            HStack {
                                Button {
                                    planner.completeTask(task)
                                } label: {
                                    Image(systemName: "circle")
                                        .foregroundStyle(PlannerTheme.purple)
                                }

                                Text(task.title)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PlannerTheme.background)
            .navigationTitle("Tasks")
        }
    }
}

// MARK: - Progress Screen

struct ProgressScreen: View {
    private var yearProgress: Double {
        let calendar = Calendar.current
        let day = calendar.ordinality(of: .day, in: .year, for: Date()) ?? 1
        let total = calendar.range(of: .day, in: .year, for: Date())?.count ?? 365
        return Double(day) / Double(total)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image(systemName: "chart.pie.fill")
                    .font(.system(size: 45))
                    .foregroundStyle(PlannerTheme.purple)

                Text("Your Year in Progress")
                    .font(.title2.bold())
                    .foregroundStyle(PlannerTheme.brown)

                Text("\(Int(yearProgress * 100))%")
                    .font(.system(size: 45, weight: .bold))
                    .foregroundStyle(PlannerTheme.purple)

                ProgressView(value: yearProgress)
                    .tint(PlannerTheme.purple)
                    .padding(.horizontal, 25)

                Text("Keep making progress, one day at a time.")
                    .foregroundStyle(PlannerTheme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PlannerTheme.background.ignoresSafeArea())
            .navigationTitle("Progress")
        }
    }
}

// MARK: - Settings Screen

struct SettingsScreen: View {
    @EnvironmentObject var planner: PlannerStore

    var body: some View {
        NavigationStack {
            List {
                Section("Permissions") {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Calendar Access", systemImage: "calendar")
                        Text(planner.calendarStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button("Allow Calendar Access") {
                            Task {
                                await planner.requestCalendarAccess()
                            }
                        }
                    }
                    .padding(.vertical, 5)

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Reminders Access", systemImage: "checkmark.circle")
                        Text(planner.remindersStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button("Allow Reminders Access") {
                            Task {
                                await planner.requestRemindersAccess()
                            }
                        }
                    }
                    .padding(.vertical, 5)
                }

                Section("Planner Widgets") {
                    Label("Home Screen Widgets", systemImage: "square.grid.2x2")
                    Label("Lock Screen Widgets", systemImage: "lock")
                    Label("Countdowns", systemImage: "hourglass")
                }

                Section("About") {
                    Text("Planner Widgets")
                    Text("Your productivity companion.")
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(PlannerTheme.background)
            .navigationTitle("Settings")
        }
    }
}
