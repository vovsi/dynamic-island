import SwiftUI

/// Expanded island: weather, today's events, today's schedule (Google account calendars), settings button.
struct DashboardView: View {
    let notchSize: CGSize
    let islandWidth: CGFloat
    let horizontalInset: CGFloat
    let updateAvailable: Bool
    let isWeatherExpanded: Bool
    let isKeepAwakePickerOpen: Bool
    let onOpenSettings: () -> Void
    let onWeatherToggle: () -> Void
    let onKeepAwakePickerToggle: () -> Void
    let onWeatherFrame: (CGRect) -> Void

    @ObservedObject private var store = CalendarStore.shared
    @ObservedObject private var keepAwake = KeepAwakeManager.shared
    @ObservedObject private var keyboardLock = KeyboardLockManager.shared
    @ObservedObject private var batteries = DeviceBatteryStore.shared
    @ObservedObject private var weather = WeatherStore.shared
    /// Redraws the row as soon as the slider in Settings moves.
    @AppStorage(AppSettings.topRowScaleKey) private var topRowScale = AppSettings.defaultTopRowScale

    /// Top row fills the notch's height, scaled by the Settings slider.
    private var rowHeight: CGFloat { IslandViewModel.topRowHeight(notchHeight: notchSize.height) }
    /// Band the row occupies: never less than the notch, more once the row is scaled up.
    private var rowBandHeight: CGFloat { IslandViewModel.topRowBandHeight(notchHeight: notchSize.height) }
    private var scale: CGFloat { AppSettings.clampedTopRowScale(topRowScale) }
    private var weatherHeight: CGFloat { rowHeight }
    private let cardSpacing: CGFloat = 10
    private let daySwitcherHeight: CGFloat = 16
    private var badgeGap: CGFloat { IslandViewModel.topRowGap }
    /// The pill asks for exactly what its icon and reading need, so the reading itself is
    /// never the thing that gets ellipsized, and badges keep the rest.
    private var minWeatherWidth: CGFloat { WeatherPill.minWidth(for: weather.current, scale: scale) }

    /// Header buttons sit right of the notch, where nothing competes for room.
    private var headerButtonSize: CGFloat { IslandViewModel.topRowButtonSize(notchHeight: notchSize.height) }

    private var badgeCount: CGFloat { CGFloat(min(batteries.devices.count, DeviceBatteryStore.maxShown)) }

    /// Badges match the header buttons, but step down (never below 22, scale or no scale) once
    /// enough accessories are connected to squeeze the weather pill out of its minimum width.
    private var badgeSize: CGFloat {
        guard badgeCount > 0 else { return headerButtonSize }
        let room = leftRoom - minWeatherWidth - badgeGap
        let fitted = room / (badgeCount * (1 + IslandViewModel.badgeSpacingRatio) - IslandViewModel.badgeSpacingRatio)
        return min(headerButtonSize, max(fitted, 22))
    }

    private var badgeSpacing: CGFloat { badgeSize * IslandViewModel.badgeSpacingRatio }

    /// Room left of the notch; the weather pill and the battery badges share it.
    private var leftRoom: CGFloat {
        max((islandWidth - notchSize.width) / 2 - horizontalInset - 8, 60)
    }

    private var batteryBarWidth: CGFloat {
        DeviceBatteryBar.width(count: Int(badgeCount), size: badgeSize, spacing: badgeSpacing)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: cardSpacing) {
                header
                DaySwitcher(store: store)
                    .frame(height: daySwitcherHeight)
                    .padding(.vertical, -cardSpacing / 2)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    HStack(alignment: .top, spacing: cardSpacing) {
                        EventsCard(store: store, now: context.date, onOpenSettings: onOpenSettings)
                        ScheduleCard(store: store, now: context.date, onOpenSettings: onOpenSettings)
                    }
                }
            }

            // Pill stays left of the notch; the forecast covers the Events card below the notch
            // (never under the camera housing, which screenshots do not show).
            HStack(spacing: badgeGap) {
                WeatherPill(
                    weather: weather,
                    isActive: isWeatherExpanded,
                    height: weatherHeight,
                    maxWidth: max(leftRoom - (batteryBarWidth > 0 ? batteryBarWidth + badgeGap : 0), 60),
                    scale: scale,
                    onToggle: onWeatherToggle,
                    onOpenSettings: onOpenSettings
                )
                .reportsWeatherFrame()
                DeviceBatteryBar(store: batteries, size: badgeSize, spacing: badgeSpacing)
            }
            .frame(height: weatherHeight)
            .padding(.top, (rowBandHeight - weatherHeight) / 2)

            if isWeatherExpanded {
                WeatherForecastPanel(weather: WeatherStore.shared, onToggle: onWeatherToggle)
                    .frame(width: (islandWidth - 2 * horizontalInset - cardSpacing) / 2)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .reportsWeatherFrame()
                    .padding(.top, rowBandHeight + cardSpacing)
                    .transition(.scale(scale: 0.92, anchor: .topLeading).combined(with: .opacity))
            }

            if isKeepAwakePickerOpen {
                KeepAwakePicker(manager: keepAwake, onClose: onKeepAwakePickerToggle)
                    .frame(maxWidth: .infinity, alignment: .topTrailing)
                    .padding(.top, rowBandHeight + 4)
                    .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .onDisappear { store.resetDay() }
        .onPreferenceChange(WeatherFrameKey.self) { frame in
            MainActor.assumeIsolated { onWeatherFrame(frame) }
        }
        .padding(.horizontal, horizontalInset)
        .padding(.bottom, 16)
    }

    /// Top row sits beside the camera housing.
    private var header: some View {
        HStack(spacing: badgeGap * 0.75) {
            Spacer(minLength: 0)
            Button(action: keyboardLock.toggle) {
                TouchpadIcon(color: keyboardLock.isLocked ? .orange : .white.opacity(0.75))
                    .frame(width: headerButtonSize * 0.54, height: headerButtonSize * 0.46)
                    .frame(width: headerButtonSize, height: headerButtonSize)
                    .background(Circle().fill(.white.opacity(keyboardLock.isLocked ? 0.2 : 0.1)))
            }
            .buttonStyle(.plain)
            .hoverHint(tr("Keyboard cleaning", "Очистка клавиатуры"))
            if let end = keepAwake.endDate {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(KeepAwakeManager.remainingText(until: end, now: context.date))
                        .font(.system(size: headerButtonSize * 0.42, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .fixedSize()
                }
                .hoverHint(tr("Anti-sleep is on", "Антисон включён"))
            }
            Button(action: onKeepAwakePickerToggle) {
                TabletIcon(color: keepAwake.isActive ? .orange : .white.opacity(0.75))
                    .frame(width: headerButtonSize * 0.46, height: headerButtonSize * 0.46)
                    .frame(width: headerButtonSize, height: headerButtonSize)
                    .background(Circle().fill(.white.opacity(isKeepAwakePickerOpen ? 0.2 : 0.1)))
            }
            .buttonStyle(.plain)
            .hoverHint(tr("Anti-sleep", "Антисон"))
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: headerButtonSize * 0.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: headerButtonSize, height: headerButtonSize)
                    .background(Circle().fill(.white.opacity(0.1)))
                    .overlay(alignment: .topTrailing) {
                        if updateAvailable {
                            Circle().fill(Color.accentColor)
                                .frame(width: headerButtonSize * 0.29, height: headerButtonSize * 0.29)
                        }
                    }
            }
            .buttonStyle(.plain)
            .hoverHint(tr("Settings", "Настройки"))
        }
        .frame(height: rowBandHeight)
        .zIndex(1) // hint bubbles hang over the cards below
    }
}

// MARK: - Keyboard lock

/// Touchpad with two buttons along its bottom edge, stroked as one path so overlaps keep an even tint.
private struct TouchpadIcon: View {
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let line = max(w * 0.11, 1.2)
            let rect = CGRect(x: 0, y: 0, width: w, height: h).insetBy(dx: line / 2, dy: line / 2)
            let buttonsTop = rect.minY + rect.height * 0.66
            Path { path in
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: w * 0.18, height: w * 0.18), style: .continuous)
                path.move(to: CGPoint(x: rect.minX, y: buttonsTop))
                path.addLine(to: CGPoint(x: rect.maxX, y: buttonsTop))
                path.move(to: CGPoint(x: rect.midX, y: buttonsTop))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            }
            .stroke(color, lineWidth: line)
        }
    }
}

// MARK: - Keep awake

/// Round tablet with a score line across it.
private struct TabletIcon: View {
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Circle().fill(color)
                Rectangle()
                    .frame(width: proxy.size.width * 1.2, height: max(proxy.size.width * 0.14, 1.2))
                    .rotationEffect(.degrees(-45))
                    .blendMode(.destinationOut)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .compositingGroup()
    }
}

/// Hour presets for the keep-awake mode, shown under the pill button.
private struct KeepAwakePicker: View {
    @ObservedObject var manager: KeepAwakeManager
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TabletIcon(color: .orange)
                    .frame(width: 10, height: 10)
                Text(tr("Keep awake for", "Не спать в течение"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer(minLength: 8)
                if manager.isActive {
                    chip(tr("Turn off", "Выключить"), tint: .red) {
                        manager.stop()
                        onClose()
                    }
                }
            }
            HStack(spacing: 5) {
                ForEach(KeepAwakeManager.presets, id: \.self) { hours in
                    chip(tr("\(hours) h", "\(hours) ч"), tint: .white) {
                        manager.activate(hours: hours)
                        onClose()
                    }
                }
            }
        }
        .padding(10)
        .fixedSize()
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(white: 0.12))
                .shadow(color: .black.opacity(0.6), radius: 14, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {}
    }

    private func chip(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(tint.opacity(0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Cards

private struct EventsCard: View {
    @ObservedObject var store: CalendarStore
    let now: Date
    let onOpenSettings: () -> Void

    var body: some View {
        Card(title: CalendarBlock.events.title, icon: "calendar", tint: .red, onTap: { openApp(bundleID: "com.apple.iCal") }) {
            if let placeholder = AccessPlaceholder(store: store, onOpenSettings: onOpenSettings) {
                placeholder
            } else if store.shownEvents.isEmpty {
                Placeholder(text: store.dayOffset == 0
                    ? tr("No events today.", "Сегодня событий нет.")
                    : tr("No events this day.", "В этот день событий нет."))
            } else {
                EventList(events: store.shownEvents, now: now) { event in
                    EventRow(event: event, now: now)
                }
                .id(store.dayOffset)
            }
        }
    }
}

private struct ScheduleCard: View {
    @ObservedObject var store: CalendarStore
    let now: Date
    let onOpenSettings: () -> Void

    private var offset: Int { store.dayOffset }

    var body: some View {
        Card(title: CalendarBlock.schedule.title, icon: "clock", tint: .blue, onTap: { openApp(bundleID: "com.apple.reminders") }) {
            if let placeholder = AccessPlaceholder(store: store, onOpenSettings: onOpenSettings) {
                placeholder
            } else if store.shownSchedule.isEmpty {
                if store.hasScheduleCalendars {
                    Placeholder(text: offset == 0
                        ? tr("Nothing scheduled today.", "На сегодня ничего не запланировано.")
                        : tr("Nothing scheduled this day.", "На этот день ничего не запланировано."))
                } else {
                    Placeholder(text: tr("Connect your Google account.", "Подключите аккаунт Google."), action: tr("Connect", "Подключить"), perform: store.openInternetAccounts)
                }
            } else {
                let next = offset == 0 ? store.shownSchedule.first { !$0.isAllDay && $0.start > now }?.id : nil
                EventList(events: store.shownSchedule, now: now) { event in
                    ScheduleRow(event: event, now: now, isNext: event.id == next)
                }
                .id(offset)
            }
        }
    }
}

/// ‹ day › under the notch: picks the day both cards show; the label returns to today.
private struct DaySwitcher: View {
    @ObservedObject var store: CalendarStore

    private var offset: Int { store.dayOffset }

    var body: some View {
        if store.access == .ready {
            HStack(spacing: 4) {
                arrow("chevron.left", delta: -1)
                Button { store.setDayOffset(0) } label: {
                    Text(label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(offset == 0 ? 0.55 : 0.9))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minWidth: 72)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(offset == 0)
                arrow("chevron.right", delta: 1)
            }
        }
    }

    private var label: String {
        switch offset {
        case 0: return tr("Today", "Сегодня")
        case -1: return tr("Yesterday", "Вчера")
        case 1: return tr("Tomorrow", "Завтра")
        default:
            let day = DayEvent.dayRange(offset: offset).start
            return day.formatted(Date.FormatStyle(locale: L10n.locale).weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    private func arrow(_ icon: String, delta: Int) -> some View {
        Button { store.shiftDay(by: delta) } label: {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 22, height: 16)
                .background(Capsule().fill(.white.opacity(0.1)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Shown instead of a card's content while calendar access is not granted.
private struct AccessPlaceholder: View {
    @ObservedObject var store: CalendarStore
    let onOpenSettings: () -> Void

    init?(store: CalendarStore, onOpenSettings: @escaping () -> Void) {
        guard store.access != .ready else { return nil }
        self.store = store
        self.onOpenSettings = onOpenSettings
    }

    var body: some View {
        if store.access == .notDetermined {
            Placeholder(text: tr("Calendar access is required.", "Нужен доступ к Календарю."), action: tr("Allow Access", "Разрешить")) {
                Task { await store.requestAccess() }
            }
        } else {
            Placeholder(text: tr("Calendar access is denied.", "Доступ к Календарю запрещён."), action: tr("Open Settings", "Открыть настройки"), perform: store.openPrivacySettings)
        }
    }
}

private struct Card<Content: View>: View {
    let title: String
    let icon: String
    let tint: Color
    let onTap: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer(minLength: 4)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.06), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture(perform: onTap)
    }
}

private func openApp(bundleID: String) {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
}

private struct Placeholder: View {
    let text: String
    var action: String?
    var perform: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(3)
            if let action {
                Button(action: perform) {
                    Text(action)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.white.opacity(0.14)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Scrollable list that starts at the first event that has not ended yet.
private struct EventList<Row: View>: View {
    let events: [DayEvent]
    let now: Date
    @ViewBuilder let row: (DayEvent) -> Row

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(events) { row($0).id($0.id) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear {
                if let focus = events.first(where: { !$0.isAllDay && !$0.hasEnded(at: now) }) {
                    proxy.scrollTo(focus.id, anchor: .top)
                }
            }
        }
    }
}

// MARK: - Rows

private func timeText(_ date: Date) -> String {
    date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: L10n.locale))
}

private struct EventRow: View {
    let event: DayEvent
    let now: Date

    var body: some View {
        HStack(spacing: 7) {
            if event.isReminder {
                Image(systemName: "circle")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(event.color)
                    .frame(width: 9)
            } else {
                Capsule()
                    .fill(event.color)
                    .frame(width: 3, height: 14)
            }
            Text(event.isAllDay ? tr("All day", "Весь день") : "\(timeText(event.start))–\(timeText(event.end))")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .fixedSize()
            Text(event.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .opacity(event.hasEnded(at: now) ? 0.4 : 1)
    }
}

private struct ScheduleRow: View {
    let event: DayEvent
    let now: Date
    let isNext: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(event.isAllDay ? tr("All day", "Весь день") : timeText(event.start))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: 40, alignment: .leading)
                .fixedSize()
            marker
            Text(event.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
            if let meetURL = event.meetURL, isJoinable {
                Button { NSWorkspace.shared.open(AppSettings.meetURLWithAccount(meetURL)) } label: {
                    Text(tr("Join", "Перейти"))
                        .font(.system(size: 9, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .frame(height: 16)
                        .background(Capsule().fill(Color(red: 0.12, green: 0.45, blue: 0.95)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .hoverHint(AppSettings.isGoogleMeet(meetURL) ? tr("Join Meet", "Перейти в Meet") : (meetURL.host ?? tr("Open link", "Открыть ссылку")))
            }
            Spacer(minLength: 4)
            badge
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isOngoing ? Color.green.opacity(0.14) : .clear)
        )
        .opacity(!event.isAllDay && event.hasEnded(at: now) ? 0.4 : 1)
    }

    private var isOngoing: Bool { !event.isAllDay && event.isOngoing(at: now) }

    /// Join button shows from `eventAlertLead` minutes before the start until the event ends.
    private var isJoinable: Bool {
        guard !event.hasEnded(at: now) else { return false }
        if event.isAllDay { return true }
        let lead = TimeInterval(max(AppSettings.eventAlertLead, 0) * 60)
        return now >= event.start.addingTimeInterval(-lead)
    }

    /// Calendar events get a color bar, reminders an empty checkbox circle.
    @ViewBuilder
    private var marker: some View {
        if event.isReminder {
            Image(systemName: "circle")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(event.color)
                .frame(width: 9)
        } else {
            Capsule()
                .fill(event.color)
                .frame(width: 3, height: 14)
                .frame(width: 9)
        }
    }

    @ViewBuilder
    private var badge: some View {
        if isOngoing {
            Text(tr("Now", "Сейчас"))
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.green)
        } else if isNext {
            Text(Self.relative(from: now, to: event.start))
                .font(.system(size: 9, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.accentColor)
        } else if !event.isAllDay && !event.isReminder {
            Text(timeText(event.end))
                .font(.system(size: 9, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.35))
        }
    }

    static func relative(from now: Date, to date: Date) -> String {
        let minutes = max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes < 60 { return tr("in \(minutes) min", "через \(minutes) мин") }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0
            ? tr("in \(hours) h", "через \(hours) ч")
            : tr("in \(hours) h \(rest) min", "через \(hours) ч \(rest) мин")
    }
}
