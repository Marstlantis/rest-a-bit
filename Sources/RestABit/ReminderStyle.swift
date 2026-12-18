import SwiftUI
import RestABitCore

struct Palette {
    let dark: Bool

    var paper: Color { dark ? Color(red: 0.094, green: 0.125, blue: 0.18) : .white }
    var ink: Color { dark ? .white : Color(red: 0.09, green: 0.12, blue: 0.17) }
    var quiet: Color { ink.opacity(0.74) }
    var track: Color { ink.opacity(0.13) }
    var accent: Color {
        dark ? Color(red: 0.60, green: 0.80, blue: 1) : Color(red: 0.14, green: 0.38, blue: 0.67)
    }
}

// Short cues sit directly over the desktop, regardless of the system appearance.
struct ReminderCapsule: View {
    let reminder: Reminder
    let message: String
    var confirm: (() -> Void)?

    private let navy = Color(red: 24/255, green: 35/255, blue: 56/255)
    private let ice = Color(red: 168/255, green: 216/255, blue: 1)

    var body: some View {
        HStack(spacing: 7) {
            ReminderGlyph(reminder: reminder, size: 15)
                .foregroundStyle(ice)
            Text(message)
                .font(.system(size: confirm == nil ? 14 : 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .accessibilityAddTraits(confirm == nil ? [] : .isHeader)
            if let confirm {
                Button(action: confirm) {
                    Text(Copy.text("知道了", "Got it"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(navy)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(ice, in: Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .padding(.leading, 6)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, confirm == nil ? 18 : 6)
        .frame(height: confirm == nil ? 36 : 42)
        .background(navy, in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.13)],
                               startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

// Keep the light inside the callout silhouette, including its pointer.
// A mostly opaque base keeps text legible over a busy desktop.
struct ReminderSurface<Outline: Shape>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let outline: Outline
    let palette: Palette

    var body: some View {
        outline.fill(palette.paper.opacity(reduceTransparency ? 1 : 0.96))
            .overlay {
                outline.fill(RadialGradient(colors: [palette.accent.opacity(0.17), .cyan.opacity(0.07),
                                                      .cyan.opacity(0)],
                                            center: UnitPoint(x: 0.12, y: 0.08),
                                            startRadius: 0, endRadius: 92))
            }
            .overlay {
                outline.stroke(LinearGradient(colors: [.white.opacity(palette.dark ? 0.30 : 0.90),
                                                        palette.accent.opacity(0.18)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .allowsHitTesting(false)
    }
}

struct CardActionStyle: ButtonStyle {
    let palette: Palette
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: primary ? .semibold : .medium))
            .padding(.horizontal, primary ? 12 : 9)
            .frame(minHeight: 31)
            .foregroundStyle(primary ? palette.paper : palette.ink)
            .background(palette.ink.opacity(primary ? 1 : (configuration.isPressed ? 0.16 : 0.07)),
                        in: Capsule())
            .opacity(primary && configuration.isPressed ? 0.78 : 1)
            .contentShape(Capsule())
    }
}
