import AppKit
import EventKit
import SwiftUI

/// Today's events split into the island's "Events" and "Schedule" blocks, refreshed in the background.
@MainActor
final class CalendarStore: ObservableObject {
    static let shared = CalendarStore()
    static let refreshInterval: TimeInterval = 5 * 60

    private static let internetAccountsURL = URL(
        string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"
    )!
    private static let calendarPrivacyURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
    )!
    private static let remindersPrivacyURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders"
    )!

    enum AccessState: Equatable {
        case ready
        case notDetermined
        case denied
    }

    @Published private(set) var access: AccessState = .notDetermined
    /// Reminders only add to the schedule, so missing access is shown in Settings, not on the island.
    @Published private(set) var remindersAccess: AccessState = .notDetermined
    @Published private(set) var events: [DayEvent] = []
    @Published private(set) var schedule: [DayEvent] = []
    @Published private(set) var calendars: [CalendarOption] = []
    @Published private(set) var lastRefresh: Date?
    /// Day both cards show, relative to today (0 = today); `events`/`schedule` always stay today's.
    @Published private(set) var dayOffset = 0
    @Published private(set) var shownEvents: [DayEvent] = []
    @Published private(set) var shownSchedule: [DayEvent] = []

    private let source = MacCalendarSource()
    private var timer: Timer?
    /// Calendar parts of `events` and `schedule`; today's reminders are merged in once fetched:
    /// all-day ones go to Events, timed ones to Schedule.
    private var calendarEvents: [DayEvent] = []
    private var scheduleEvents: [DayEvent] = []
    private var reminders: [DayEvent] = []
    private var remindersTask: Task<Void, Never>?
    private var shownRemindersTask: Task<Void, Never>?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    var hasScheduleCalendars: Bool { calendars.contains { $0.block == .schedule } }

    // MARK: - Lifecycle

    func start() {
        guard timer == nil else { return }

        let timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { _ in
            MainActor.assumeIsolated { CalendarStore.shared.refresh() }
        }
        timer.tolerance = 30
        self.timer = timer

        observe(NotificationCenter.default, .EKEventStoreChanged) { $0.reload() }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { $0.refresh() }

        Task {
            if source.access == .notDetermined { _ = await source.requestAccess() }
            if source.remindersAccess == .notDetermined { _ = await source.requestRemindersAccess() }
            refresh()
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping (CalendarStore) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { action(CalendarStore.shared) }
        }
        observers.append((center, token))
    }

    // MARK: - Refresh

    /// Syncs remote accounts and reloads today's events.
    func refresh() {
        if source.access == .granted { source.reloadSources() }
        reload()
    }

    private func reload() {
        access = Self.state(source.access)
        remindersAccess = Self.state(source.remindersAccess)
        guard access == .ready else {
            events = []
            calendarEvents = []
            scheduleEvents = []
            reminders = []
            schedule = []
            calendars = []
            shownEvents = []
            shownSchedule = []
            return
        }

        let overrides = AppSettings.calendarBlocks
        calendars = source.calendars()
            .map {
                CalendarOption(
                    id: $0.id,
                    title: $0.title,
                    accountID: $0.accountID,
                    account: $0.account,
                    color: $0.color,
                    block: overrides[$0.id] ?? ($0.isRemoteAccount ? .schedule : .events)
                )
            }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }

        let blocks = Dictionary(uniqueKeysWithValues: calendars.map { ($0.id, $0.block) })
        let today = DayEvent.todayRange()
        let all = source.events(
            from: today.start,
            to: today.end,
            calendarIDs: Set(calendars.filter { $0.block != .hidden }.map(\.id))
        )
        calendarEvents = all.filter { blocks[$0.calendarID] == .events }
        scheduleEvents = all.filter { blocks[$0.calendarID] == .schedule }
        mergeReminders()
        lastRefresh = Date()
        loadShownDay()

        remindersTask?.cancel()
        remindersTask = Task {
            let fetched = await source.reminders(from: today.start, to: today.end)
            guard !Task.isCancelled else { return }
            reminders = fetched
            mergeReminders()
        }
    }

    private func mergeReminders() {
        events = Self.merge(calendarEvents, reminders.filter(\.isAllDay))
        schedule = Self.merge(scheduleEvents, reminders.filter { !$0.isAllDay })
        if dayOffset == 0 {
            shownEvents = events
            shownSchedule = schedule
        }
    }

    private static func merge(_ events: [DayEvent], _ reminders: [DayEvent]) -> [DayEvent] {
        (events + reminders).sorted(by: DayEvent.order)
    }

    // MARK: - Day browsing

    func shiftDay(by delta: Int) {
        setDayOffset(dayOffset + delta)
    }

    func setDayOffset(_ offset: Int) {
        dayOffset = offset
        loadShownDay()
    }

    /// Back to today, e.g. when the island collapses.
    func resetDay() {
        if dayOffset != 0 { setDayOffset(0) }
    }

    private func loadShownDay() {
        let offset = dayOffset
        shownRemindersTask?.cancel()
        guard access == .ready else { return }
        guard offset != 0 else {
            shownEvents = events
            shownSchedule = schedule
            return
        }

        let blocks = Dictionary(uniqueKeysWithValues: calendars.map { ($0.id, $0.block) })
        let range = DayEvent.dayRange(offset: offset)
        let all = source.events(
            from: range.start,
            to: range.end,
            calendarIDs: Set(calendars.filter { $0.block != .hidden }.map(\.id))
        )
        let dayEvents = all.filter { blocks[$0.calendarID] == .events }
        let daySchedule = all.filter { blocks[$0.calendarID] == .schedule }
        shownEvents = dayEvents
        shownSchedule = daySchedule.sorted(by: DayEvent.order)
        shownRemindersTask = Task {
            let dayReminders = await source.reminders(from: range.start, to: range.end)
            guard !Task.isCancelled, dayOffset == offset else { return }
            shownEvents = Self.merge(dayEvents, dayReminders.filter(\.isAllDay))
            shownSchedule = Self.merge(daySchedule, dayReminders.filter { !$0.isAllDay })
        }
    }

    // MARK: - Actions

    func requestAccess() async {
        _ = await source.requestAccess()
        if source.remindersAccess == .notDetermined { _ = await source.requestRemindersAccess() }
        refresh()
    }

    func setBlock(_ block: CalendarBlock, for calendarID: String) {
        var overrides = AppSettings.calendarBlocks
        overrides[calendarID] = block
        AppSettings.calendarBlocks = overrides
        reload()
    }

    /// Google is connected through System Settings → Internet Accounts; EventKit picks it up automatically.
    func openInternetAccounts() {
        NSWorkspace.shared.open(Self.internetAccountsURL)
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(Self.calendarPrivacyURL)
    }

    func requestRemindersAccess() async {
        _ = await source.requestRemindersAccess()
        refresh()
    }

    func openRemindersPrivacySettings() {
        NSWorkspace.shared.open(Self.remindersPrivacyURL)
    }

    private static func state(_ access: MacCalendarSource.Access) -> AccessState {
        switch access {
        case .granted: return .ready
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        }
    }
}
