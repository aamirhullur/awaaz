import SwiftUI

/// The one button of the app, the mock's .btn: a 28 pt lifted pill with a hairline (secondary),
/// the system accent filled (primary, the one action a sheet exists for), or the secondary
/// chrome with the title in danger (destructive, a button that asks before it deletes) and
/// danger filled (the button in a confirmation that deletes). A press scales it to 0.97 over
/// 120 ms ease-out, never under Reduce Motion; keyboard focus keeps the system focus ring.
struct AwaazButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
        case destructive
        case destructiveProminent
    }

    enum Size {
        case regular
        case small
    }

    var kind: Kind = .secondary
    var size: Size = .regular

    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration, kind: kind, size: size)
    }

    private struct Styled: View {
        let configuration: Configuration
        let kind: Kind
        let size: Size
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(
                cornerRadius: Brand.Control.radius, style: .continuous)
            configuration.label
                .font(size == .regular ? Brand.Control.font : Brand.Control.smallFont)
                .labelStyle(SymbolTitleLabelStyle())
                .lineLimit(1)
                .foregroundStyle(foreground)
                .padding(
                    .horizontal,
                    size == .regular ? Brand.Control.padding : Brand.Control.smallPadding
                )
                .frame(
                    height: size == .regular ? Brand.Control.height : Brand.Control.smallHeight
                )
                .background(fill, in: shape)
                .overlay {
                    if hasHairline {
                        shape.strokeBorder(Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth)
                    }
                }
                .contentShape(shape)
                .opacity(isEnabled ? 1 : Brand.Control.disabledOpacity)
                .scaleEffect(
                    configuration.isPressed && !reduceMotion ? Brand.Control.pressedScale : 1
                )
                .animation(reduceMotion ? nil : Brand.Control.press, value: configuration.isPressed)
        }

        private var hasHairline: Bool {
            kind == .secondary || kind == .destructive
        }

        private var fill: Color {
            switch kind {
            case .primary: .accentColor
            case .destructiveProminent: Brand.Color.danger
            case .secondary, .destructive:
                configuration.isPressed ? Brand.Color.wellDeep : Brand.Color.control
            }
        }

        private var foreground: Color {
            switch kind {
            case .primary: .white
            case .destructiveProminent: Brand.Color.onAccent
            case .secondary: Brand.Color.textPrimary
            case .destructive: Brand.Color.danger
            }
        }
    }
}

/// A symbol before the title at the button's own gap, smaller than the title, as the mock's
/// 13 pt symbols sit beside its 13 pt titles.
private struct SymbolTitleLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Brand.Control.symbolGap) {
            configuration.icon
                .imageScale(.small)
            configuration.title
        }
    }
}

/// A borderless symbol button, the mock's .ib: textSecondary on nothing, a hover wash, the same
/// press as every button.
struct AwaazIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration)
    }

    private struct Styled: View {
        let configuration: Configuration
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Brand.Control.radius, style: .continuous)
            configuration.label
                .labelStyle(.iconOnly)
                .foregroundStyle(Brand.Color.textSecondary)
                .frame(width: Brand.Control.iconSize, height: Brand.Control.iconSize)
                .background(
                    configuration.isPressed
                        ? Brand.Color.selection : isHovered ? Brand.Color.hover : .clear,
                    in: shape
                )
                .contentShape(shape)
                .opacity(isEnabled ? 1 : Brand.Control.disabledOpacity)
                .scaleEffect(
                    configuration.isPressed && !reduceMotion ? Brand.Control.pressedScale : 1
                )
                .animation(reduceMotion ? nil : Brand.Control.press, value: configuration.isPressed)
                .onHover { isHovered = $0 }
        }
    }
}

extension ButtonStyle where Self == AwaazButtonStyle {
    /// The secondary button: every action that is not the one a sheet exists for.
    static var awaaz: AwaazButtonStyle { AwaazButtonStyle() }
    /// The primary button: Add, Save, the one action a sheet exists for.
    static var awaazPrimary: AwaazButtonStyle { AwaazButtonStyle(kind: .primary) }
    /// A button that asks before it deletes: Delete All..., Remove All Learned Words...
    static var awaazDestructive: AwaazButtonStyle { AwaazButtonStyle(kind: .destructive) }
    /// The button in a confirmation that deletes.
    static var awaazDestructiveProminent: AwaazButtonStyle {
        AwaazButtonStyle(kind: .destructiveProminent)
    }
    /// The small secondary button, in a card row or a strip.
    static var awaazSmall: AwaazButtonStyle { AwaazButtonStyle(size: .small) }
    /// The small destructive button, in a card row.
    static var awaazSmallDestructive: AwaazButtonStyle {
        AwaazButtonStyle(kind: .destructive, size: .small)
    }
}

extension ButtonStyle where Self == AwaazIconButtonStyle {
    /// A borderless symbol button.
    static var awaazIcon: AwaazIconButtonStyle { AwaazIconButtonStyle() }
}
