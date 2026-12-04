import SwiftUI

struct IslandRootView: View {
    static let coordinateSpace = "island"

    @ObservedObject var viewModel: IslandViewModel
    @ObservedObject private var updates = UpdateManager.shared
    @AppStorage(AppSettings.languageKey) private var language = AppLanguage.system.rawValue
    @AppStorage(AppSettings.islandThemeKey) private var themeRaw = IslandTheme.dark.rawValue
    var onTap: () -> Void

    var body: some View {
        let size = viewModel.size
        let shape = NotchShape(topRadius: viewModel.topRadius, bottomRadius: viewModel.bottomRadius)
        let theme = IslandTheme(rawValue: themeRaw) ?? .dark

        ZStack(alignment: .top) {
            IslandBackground(
                theme: theme,
                shape: shape,
                isExpanded: viewModel.isExpanded,
                notchHeight: viewModel.notch.size.height,
                fadeHeight: viewModel.expandedSize.height
            )

            ZStack(alignment: .top) {
                if viewModel.isExpanded {
                    DashboardView(
                        notchSize: viewModel.notch.size,
                        islandWidth: viewModel.expandedSize.width,
                        horizontalInset: IslandViewModel.expandedInset,
                        updateAvailable: updates.isUpdateAvailable,
                        isWeatherExpanded: viewModel.isWeatherExpanded,
                        isKeepAwakePickerOpen: viewModel.isKeepAwakePickerOpen,
                        onOpenSettings: viewModel.onOpenSettings,
                        onWeatherToggle: viewModel.onWeatherToggle,
                        onKeepAwakePickerToggle: viewModel.onKeepAwakePickerToggle,
                        onWeatherFrame: { viewModel.weatherFrame = $0 }
                    )
                    .id(language)
                    .transition(.islandContent)
                } else if viewModel.hasEventAlert, let eventStart = viewModel.eventAlertStart {
                    EventAlertIndicator(
                        eventStart: eventStart,
                        sideWidth: IslandViewModel.alertSideWidth
                            + (viewModel.showsMeetButton ? IslandViewModel.meetExtraSideWidth : 0),
                        inset: viewModel.topRadius,
                        isHovering: viewModel.isHovering,
                        meetURL: viewModel.eventAlertMeetURL,
                        onDismiss: viewModel.onDismissEventAlert
                    )
                        .frame(height: viewModel.notch.size.height)
                        .transition(.opacity)
                } else if let battery = viewModel.batteryAlert {
                    LowBatteryIndicator(
                        device: battery,
                        sideWidth: IslandViewModel.alertSideWidth,
                        inset: viewModel.topRadius,
                        isHovering: viewModel.isHovering,
                        onDismiss: viewModel.onDismissBatteryAlert
                    )
                        .frame(height: viewModel.notch.size.height)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .coordinateSpace(name: Self.coordinateSpace)
            .environment(\.islandWidth, size.width)
            .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(shape)
        .onTapGesture { onTap() }
        .contextMenu {
            Button(tr("Settings…", "Настройки…")) { viewModel.onOpenSettings() }
            Button(tr("Check for Updates", "Проверить обновления")) { Task { await UpdateManager.shared.check() } }
            Divider()
            Button(tr("Quit Dynamic Island", "Завершить Dynamic Island")) { NSApp.terminate(nil) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .environment(\.islandTheme, theme)
        .environment(\.locale, L10n.locale)
    }
}

// MARK: - Event alert

/// Collapsed-island signal for a schedule event: pulsing red dot on the left, mm:ss countdown to the start on the right
/// (blue, red once it hits 00:00). On hover the countdown turns into a close button that dismisses the current alert.
private struct EventAlertIndicator: View {
    let eventStart: Date
    let sideWidth: CGFloat
    let inset: CGFloat
    let isHovering: Bool
    let meetURL: URL?
    let onDismiss: () -> Void

    private static let countdownColor = Color(red: 0.3, green: 0.68, blue: 1.0)

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                if isHovering, let meetURL {
                    Button {
                        NSWorkspace.shared.open(AppSettings.meetURLWithAccount(meetURL))
                        onDismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "video.fill")
                            Text(AppSettings.isGoogleMeet(meetURL) ? tr("Join Meet", "Перейти в Meet") : tr("Join", "Перейти"))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 20)
                        .background(Capsule().fill(Color(red: 0.12, green: 0.45, blue: 0.95)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 10)
                    .transition(.opacity)
                } else {
                    PulsingDot()
                        .frame(width: sideWidth)
                }
            }
            .frame(width: sideWidth, alignment: .leading)

            Spacer(minLength: 0)

            ZStack {
                if isHovering {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: IslandViewModel.alertSideWidth, height: IslandViewModel.alertSideWidth)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tr("Dismiss this alert", "Скрыть напоминание"))
                    .transition(.opacity)
                } else {
                    // Ticks aligned to the event start so the display flips exactly on whole seconds.
                    TimelineView(.periodic(from: eventStart.addingTimeInterval(-86_400), by: 1)) { context in
                        let remaining = max(0, Int(ceil(eventStart.timeIntervalSince(context.date))))
                        Text(String(format: "%02d:%02d", remaining / 60, remaining % 60))
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(remaining > 0 ? Self.countdownColor : .red)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .transition(.opacity)
                }
            }
            .frame(width: sideWidth, alignment: isHovering ? .trailing : .center)
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, inset)
    }
}

// MARK: - Low battery alert

/// Collapsed-island signal for an accessory that needs charging: pulsing red dot on the left, the device
/// icon inside its (red) battery ring on the right. It stays up until the device is put on a charger;
/// on hover the badge turns into a close button that hides it until the device charges and drains again.
private struct LowBatteryIndicator: View {
    let device: DeviceBattery
    let sideWidth: CGFloat
    let inset: CGFloat
    let isHovering: Bool
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            PulsingDot()
                .frame(width: sideWidth)

            Spacer(minLength: 0)

            ZStack {
                if isHovering {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: sideWidth, height: sideWidth)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tr("Dismiss this alert", "Скрыть напоминание"))
                    .transition(.opacity)
                } else {
                    DeviceBatteryBadge(device: device, size: 22)
                        .hoverHint(device.label)
                        .transition(.opacity)
                }
            }
            .frame(width: sideWidth)
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, inset)
    }
}

/// Red dot that breathes once every 1.6 s. The breathing is a Core Animation layer animation, run by
/// the render server: a SwiftUI timeline would re-render the view 30 times a second for as long as an
/// alert is up, which can be hours for a low accessory battery. In power saving mode the dot holds still.
private struct PulsingDot: View {
    @AppStorage(AppSettings.powerSavingKey) private var powerSaving = false

    var body: some View {
        PulsingDotLayerView(animated: !powerSaving)
            .frame(width: 8, height: 8)
    }
}

private struct PulsingDotLayerView: NSViewRepresentable {
    private static let period: CFTimeInterval = 1.6
    private static let animationKey = "breathe"

    let animated: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = view.layer!
        layer.backgroundColor = NSColor.systemRed.cgColor
        layer.cornerRadius = 4
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let layer = view.layer else { return }
        let running = layer.animation(forKey: Self.animationKey) != nil
        guard animated != running else { return }
        if animated {
            let breathe = CABasicAnimation(keyPath: "opacity")
            breathe.fromValue = 1.0
            breathe.toValue = 0.3
            breathe.duration = Self.period / 2
            breathe.autoreverses = true
            breathe.repeatCount = .infinity
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breathe.isRemovedOnCompletion = false
            layer.add(breathe, forKey: Self.animationKey)
        } else {
            layer.removeAnimation(forKey: Self.animationKey)
        }
    }
}

// MARK: - Content transition

private struct BlurScaleModifier: ViewModifier {
    var progress: CGFloat // 0 = hidden, 1 = visible

    func body(content: Content) -> some View {
        content
            .blur(radius: (1 - progress) * 10)
            .scaleEffect(0.86 + 0.14 * progress, anchor: .top)
            .opacity(progress)
    }
}

extension AnyTransition {
    static var islandContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(
                active: BlurScaleModifier(progress: 0),
                identity: BlurScaleModifier(progress: 1)
            )
            .animation(.spring(response: 0.42, dampingFraction: 0.82).delay(0.06)),
            removal: .modifier(
                active: BlurScaleModifier(progress: 0),
                identity: BlurScaleModifier(progress: 1)
            )
            .animation(.easeIn(duration: 0.14))
        )
    }
}
