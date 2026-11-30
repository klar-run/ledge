import EventKit
import SwiftUI

/// Today's upcoming events, plus a heads-up shortly before each one starts.
/// Calendar access is only requested when the user presses "Allow" on the card.
@MainActor
final class CalendarService: ObservableObject {
    struct Item: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let color: Color
        let isAllDay: Bool
    }

    @Published private(set) var events: [Item] = []
    @Published private(set) var authorized = false
    @Published private(set) var denied = false

    var onSoon: ((Item) -> Void)?

    private let store = EKEventStore()
    private var timer: Timer?
    private var announced: Set<String> = []

    init() {
        refreshStatus()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func requestAccess() {
        Task { @MainActor in
            _ = try? await store.requestFullAccessToEvents()
            refreshStatus()
        }
    }

    private func refreshStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        authorized = status == .fullAccess
        denied = status == .denied || status == .restricted
        if authorized { reload(); startTimer() }
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func reload() {
        guard authorized else { return }
        let now = Date()
        let endOfDay = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
        let predicate = store.predicateForEvents(withStart: now, end: endOfDay, calendars: nil)
        events = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(6)
            .map { e in
                Item(id: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? "Untitled",
                     start: e.startDate, end: e.endDate,
                     color: Color(nsColor: e.calendar?.color ?? .systemRed), isAllDay: e.isAllDay)
            }
        for e in events where !e.isAllDay && !announced.contains(e.id) {
            let lead = e.start.timeIntervalSince(now)
            if lead > 0 && lead <= 5 * 60 {
                announced.insert(e.id)
                onSoon?(e)
            }
        }
    }
}
