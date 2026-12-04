import SwiftUI

/// Look of the island, chosen in Settings.
enum IslandTheme: String, CaseIterable, Identifiable {
    /// Solid black, blending into the camera housing.
    case dark
    /// Liquid glass: black over the camera housing fading into a fully clear island, with the
    /// cards and controls as separate drops of glass, like Control Center.
    case glass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return tr("Dark", "Тёмная")
        case .glass: return tr("Transparent", "Прозрачная")
        }
    }
}

private struct IslandThemeKey: EnvironmentKey {
    static let defaultValue: IslandTheme = .dark
}

extension EnvironmentValues {
    var islandTheme: IslandTheme {
        get { self[IslandThemeKey.self] }
        set { self[IslandThemeKey.self] = newValue }
    }
}

// MARK: - Island background

/// The island's own body: solid black, or a black fade that keeps the camera housing pitch black
/// and clears up to nothing towards the bottom (the glass is on the cards, not under them).
struct IslandBackground<S: Shape>: View {
    let theme: IslandTheme
    let shape: S
    let isExpanded: Bool
    let notchHeight: CGFloat
    /// Height the fade is laid out for: the expanded island's. The collapsed island only shows its
    /// top, which is still fully black, and expanding reveals the fade instead of stretching it.
    let fadeHeight: CGFloat

    var body: some View {
        switch theme {
        case .dark:
            shape
                .fill(Color.black)
                .shadow(
                    color: .black.opacity(isExpanded ? 0.55 : 0),
                    radius: isExpanded ? 18 : 0,
                    y: isExpanded ? 8 : 0
                )
        case .glass:
            // An overlay never sizes its base, so the taller fade cannot stretch the clip
            // (or the island) below the island's current height.
            Color.clear
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Self.fade(notchHeight: notchHeight, height: fadeHeight))
                        .frame(height: max(fadeHeight, notchHeight))
                }
                .clipShape(shape)
        }
    }

    /// Share of the island's height where the fade has cleared completely.
    static var fadeEnd: Double { 0.6 }

    /// Pitch black down to the bottom of the camera housing, then a smoothstep fade that is fully
    /// clear by `fadeEnd`: flat at both ends, so neither shows a seam. Sampled densely so the
    /// curve has no visible kinks or bands.
    static func fade(notchHeight: CGFloat, height: CGFloat) -> LinearGradient {
        let height = max(height, notchHeight, 1)
        let start = min(notchHeight / height, 1)
        let end = max(start, fadeEnd)
        let samples = 48
        var stops = [Gradient.Stop(color: .black, location: 0)]
        for i in 0...samples {
            let t = Double(i) / Double(samples)
            let eased = t * t * (3 - 2 * t)
            stops.append(Gradient.Stop(
                color: .black.opacity(1 - eased),
                location: start + (end - start) * t
            ))
        }
        stops.append(Gradient.Stop(color: .clear, location: 1))
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Surfaces

/// Light catching the rim of a glass pane: brighter at the top left, faint in the middle.
private let glassRim = LinearGradient(
    stops: [
        .init(color: .white.opacity(0.38), location: 0),
        .init(color: .white.opacity(0.08), location: 0.45),
        .init(color: .white.opacity(0.04), location: 0.6),
        .init(color: .white.opacity(0.18), location: 1),
    ],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
)

/// Popover or tooltip floating over the island.
private struct FloatingSurface: ViewModifier {
    @Environment(\.islandTheme) private var theme
    let cornerRadius: CGFloat
    let fillWhite: Double
    let shadowOpacity: Double
    let shadowRadius: CGFloat
    let shadowY: CGFloat
    let strokeOpacity: Double

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch theme {
        case .dark:
            content
                .background(
                    shape
                        .fill(Color(white: fillWhite))
                        .shadow(color: .black.opacity(shadowOpacity), radius: shadowRadius, y: shadowY)
                )
                .overlay(shape.strokeBorder(.white.opacity(strokeOpacity), lineWidth: 1))
        case .glass:
            if #available(macOS 26.0, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                content
                    .background(shape.fill(.ultraThinMaterial))
                    .overlay(shape.strokeBorder(glassRim, lineWidth: 1))
            }
        }
    }
}

/// Card laid on the island's body.
private struct CardSurface: ViewModifier {
    @Environment(\.islandTheme) private var theme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch theme {
        case .dark:
            content
                .background(shape.fill(.white.opacity(0.07)))
                .overlay(shape.strokeBorder(.white.opacity(0.06), lineWidth: 1))
        case .glass:
            if #available(macOS 26.0, *) {
                content.glassEffect(.clear.interactive(), in: shape)
            } else {
                content
                    .background(shape.fill(.ultraThinMaterial))
                    .overlay(shape.strokeBorder(glassRim, lineWidth: 1))
            }
        }
    }
}

/// Small control on the island: round header button, weather pill, day arrows.
private struct ControlSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.islandTheme) private var theme
    let shape: S
    let darkFill: Color
    let isActive: Bool

    func body(content: Content) -> some View {
        switch theme {
        case .dark:
            content.background(shape.fill(darkFill))
        case .glass:
            if #available(macOS 26.0, *) {
                let tint: Color? = isActive ? Color.white.opacity(0.18) : nil
                content.glassEffect(Glass.clear.tint(tint).interactive(), in: shape)
            } else {
                content
                    .background(shape.fill(.white.opacity(isActive ? 0.2 : 0.08)))
                    .overlay(shape.strokeBorder(glassRim, lineWidth: 1))
            }
        }
    }
}

extension View {
    func islandFloatingSurface(
        cornerRadius: CGFloat,
        fillWhite: Double,
        shadowOpacity: Double,
        shadowRadius: CGFloat,
        shadowY: CGFloat,
        strokeOpacity: Double
    ) -> some View {
        modifier(FloatingSurface(
            cornerRadius: cornerRadius,
            fillWhite: fillWhite,
            shadowOpacity: shadowOpacity,
            shadowRadius: shadowRadius,
            shadowY: shadowY,
            strokeOpacity: strokeOpacity
        ))
    }

    func islandCardSurface(cornerRadius: CGFloat) -> some View {
        modifier(CardSurface(cornerRadius: cornerRadius))
    }

    /// `darkFill` is the control's fill in the dark theme; `isActive` lights the glass drop up.
    func islandControlSurface(_ shape: some InsettableShape, darkFill: Color, isActive: Bool = false) -> some View {
        modifier(ControlSurface(shape: shape, darkFill: darkFill, isActive: isActive))
    }
}
