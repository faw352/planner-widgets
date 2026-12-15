
import SwiftUI
import EventKit
import WidgetKit

@main
struct PlannerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var calendarStatus = "Calendar access not requested yet"
    @State private var remindersStatus = "Reminders access not requested yet"

    var body: some View {
        VStack(spacing: 20) {

            Text("Planner Widgets")
                .font(.largeTitle.bold())

            Text("Give Planner Widgets access to your calendar and reminders to use all its features.")
                .multilineTextAlignment(.center)

            Divider()

            Button("Allow Calendar Access") {
                Task {
                    await requestCalendarAccess()
                }
            }
            .buttonStyle(.borderedProminent)

            Text(calendarStatus)
                .foregroundStyle(.secondary)

            Button("Allow Reminders Access") {
                Task {
                    await requestRemindersAccess()
                }
            }
            .buttonStyle(.borderedProminent)

            Text(remindersStatus)
                .foregroundStyle(.secondary)

            Spacer()

            Text("After granting access, long-press your Home Screen, tap +, and add your Planner Widgets.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding()
    }

    func requestCalendarAccess() async {
        let store = EKEventStore()

        do {
            let granted = try await store.requestFullAccessToEvents()

            calendarStatus = granted
                ? "Calendar access granted"
                : "Calendar access denied"

            WidgetCenter.shared.reloadAllTimelines()

        } catch {
            calendarStatus = "Error: \(error.localizedDescription)"
        }
    }

    func requestRemindersAccess() async {
        let store = EKEventStore()

        do {
            let granted = try await store.requestFullAccessToReminders()

            remindersStatus = granted
                ? "Reminders access granted"
                : "Reminders access denied"

            WidgetCenter.shared.reloadAllTimelines()

        } catch {
            remindersStatus = "Error: \(error.localizedDescription)"
        }
    }
}
