import SwiftUI
import EventKit
import WidgetKit

@main
struct PlannerApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var status = "Calendar access not requested yet"

    var body: some View {
        VStack(spacing: 18) {
            Text("Planner Widgets").font(.largeTitle.bold())
            Text("Allow calendar access, then long-press your Home Screen, tap +, and add Month + Agenda, Year Progress, or Week Strip.")
                .multilineTextAlignment(.center)
            Button("Allow Calendar Access") { Task { await request() } }
                .buttonStyle(.borderedProminent)
            Text(status).foregroundStyle(.secondary)
        }
        .padding()
    }

    func request() async {
        let store = EKEventStore()
        do {
            let ok = try await store.requestFullAccessToEvents()
            status = ok ? "Access granted" : "Access denied"
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            status = "Error: \(error.localizedDescription)"
        }
    }
}
