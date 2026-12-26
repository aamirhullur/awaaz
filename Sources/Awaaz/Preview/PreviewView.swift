import AppKit
import SwiftUI
import Synchronization

// ADR 0011 D283
struct PreviewView: View {
    static var old = false
    static var stopsTextClock = false
    static var misjudges = false
    static var ticks = 0
    nonisolated static let draws = Atomic<Int>(0)
    let model: PreviewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        surfaced
            .overlay {
                shape.strokeBorder(
                    Brand.Panel.innerEdge(dark: dark, increasedContrast: contrast == .increased),
                    lineWidth: Brand.Panel.edgeWidth)
            }
            .overlay {
                shape.inset(by: -Brand.Panel.edgeWidth / 2)
                    .stroke(
                        Brand.Panel.outerEdge(
                            dark: dark, increasedContrast: contrast == .increased),
                        lineWidth: Brand.Panel.edgeWidth)
            }
            .shadow(
                color: .black.opacity(Brand.Panel.contactShadowOpacity(dark: dark)),
                radius: Brand.Panel.contactShadowRadius, y: Brand.Panel.contactShadowOffset
            )
            .shadow(
                color: .black.opacity(Brand.Panel.shadowOpacity(dark: dark)),
                radius: Brand.Panel.shadowRadius, y: Brand.Panel.shadowOffset
            )
            .opacity(model.standsAside ? Brand.Panel.asideOpacity : 1)
            .animation(Brand.Motion.standAside, value: model.standsAside)
            .overlay(alignment: .topTrailing) {
                ZStack {
                    if model.showsLockBadge {
                        PreviewLockBadge()
                            .transition(badgeTransition)
                    }
                }
                .offset(x: -Brand.Panel.lockBadgeTrailing, y: -Brand.Panel.lockBadgeOverhang)
                .animation(badgeAnimation, value: model.showsLockBadge)
            }
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { size in
                model.contentSize = size
            }
            .scaleEffect(dispatchScale, anchor: .center)
            .opacity(model.dispatch.opacity)
            .opacity(model.isPresented ? 1 : 0)
            .scaleEffect(
                model.isPresented || reduceMotion ? 1 : Brand.Panel.showScale, anchor: .bottom
            )
            .blur(radius: model.isPresented || reduceMotion ? 0 : Brand.Panel.showBlur)
    }

    // ADR 0011 D284
    @ViewBuilder private var surfaced: some View {
        if let notice = model.shownPhase.notice {
            PreviewNoticeView(notice: notice, model: model)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: model.cardWidth, alignment: .leading)
                .layoutProbe("card")
                .clipShape(shape)
                .background(Brand.Color.surfaceElevated, in: shape)
        } else {
            content
                .transaction {
                    $0.animation = $0.panelGrowth?.width ?? $0.animation
                } body: {
                    $0.modifier(PanelLength(axis: .horizontal, length: panelWidth))
                }
                .transaction {
                    $0.animation = $0.panelGrowth?.height ?? $0.animation
                } body: {
                    $0.modifier(PanelLength(axis: .vertical, length: panelHeight))
                }
                .layoutProbe("card")
                .clipShape(shape)
                .background(Brand.Color.surfaceElevated, in: shape)
        }
    }

    // ADR 0011 D393
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if Self.old {
                    OldTextBlock(
                        text: model.text, isRunning: isRunning, height: model.textHeight
                    ) { natural in
                        if natural != model.textHeight {
                            model.textHeight = natural
                        }
                    }
                } else {
                    PreviewTextBlock(
                        text: model.text, isRunning: isRunning && !Self.stopsTextClock,
                        width: Self.misjudges ? rowWidth - 60 : rowWidth,
                        height: model.textHeight
                    ) { natural in
                        if natural != model.textHeight {
                            model.textHeight = natural
                        }
                    }
                    .equatable()
                }
            }
            // ADR 0011 D395
            .transaction { $0.animation = $0.panelGrowth?.height ?? $0.animation }
            .transaction {
                $0.animation = $0.panelGrowth?.words ?? $0.animation
            } body: {
                $0.opacity(model.isCard ? 1 : 0)
            }
            .layoutProbe("text", drawn: model.isCard)
            PreviewCaptionRow(
                model: model, slotWidth: slotWidth, isRunning: isRunning, rowWidth: rowWidth,
                showsHint: model.isCard
            )
            // ADR 0011 D285
            .frame(
                width: model.shownPhase.isCarrying
                    ? panelWidth - 2 * Brand.Panel.paddingHorizontal : nil, alignment: .leading)
        }
        .padding(.top, Brand.Panel.textTop)
        .padding(.horizontal, Brand.Panel.paddingHorizontal)
        .frame(width: model.cardWidth, alignment: .leading)
        .opacity(model.dispatch.contentOpacity)
    }

    private var badgeTransition: AnyTransition {
        reduceMotion
            ? .opacity : .scale(scale: Brand.Panel.lockBadgeScale).combined(with: .opacity)
    }

    private var badgeAnimation: Animation {
        reduceMotion ? Brand.Motion.Reduced.stateSwap : Brand.Motion.lockBadge
    }

    private var panelWidth: CGFloat {
        guard !model.isCard else { return model.cardWidth }
        let indicator: CGFloat =
            switch model.shownPhase.indicator {
            case .trace: slotWidth + Brand.Panel.caretGap + Brand.Panel.caretWidth
            case .inserted, .clipboard, .countdown, .error: Brand.Panel.indicatorSymbolSize
            }
        let actions = model.shownPhase.isCarrying ? Brand.Panel.carryActionsWidth : 0
        let width =
            2 * Brand.Panel.paddingHorizontal + indicator + Brand.Panel.indicatorGap
            + Self.captionWidth(model.caption) + actions
        return min(width.rounded(.up), model.cardWidth)
    }

    private var panelHeight: CGFloat {
        guard model.isCard else { return Brand.Panel.captionRowHeight }
        let height =
            Brand.Panel.textTop + min(model.textHeight, PreviewTextBlock.maxHeight)
            + Brand.Panel.captionRowHeight
        return height.rounded(.up)
    }

    private var slotWidth: CGFloat {
        model.isCard ? Brand.Panel.traceSlotMaxWidth : model.levels.pillSlotWidth
    }

    private var rowWidth: CGFloat {
        model.cardWidth - 2 * Brand.Panel.paddingHorizontal
    }

    private var isRunning: Bool {
        model.isPresented || model.phase != .idle
    }

    private var dispatchScale: CGFloat {
        1 - (1 - Brand.Panel.dispatchScale) * model.dispatch.progress
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Brand.Panel.cornerRadius, style: .continuous)
    }

    private static func captionWidth(_ caption: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: Brand.Font.Size.panelCaption, weight: .medium)
        let attributed = NSAttributedString(
            string: caption,
            attributes: [.font: font, .kern: Brand.Font.Tracking.panelCaption])
        return attributed.size().width.rounded(.up)
    }
}

// ADR 0011 D286
struct CarryActions: View {
    let model: PreviewModel
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
            Text("Done")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
            Text("esc")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(hintColor)
                .padding(.horizontal, 3)
                .frame(minWidth: 15, minHeight: 15)
                .overlay {
                    RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
                        .strokeBorder(Brand.Color.separator, lineWidth: 1)
                }
                .layoutProbe("done.esc")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 22)
        .background(Brand.Color.surface, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Brand.Color.separator, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.05), radius: 0.5, y: 1)
        .layoutProbe("done")
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            model.carryDoneFrame = frame
        }
        .accessibilityElement()
        .accessibilityLabel("Done, keep it copied")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.carryDone?() }
        .accessibilityIdentifier("pill.carryDone")
        .fixedSize()
    }

    private var hintColor: Color {
        contrast == .increased ? Brand.Color.textSecondary : Brand.Color.textTertiary
    }
}

// ADR 0011 D390
nonisolated struct PanelLength: ViewModifier, Animatable {
    let axis: Axis
    var length: CGFloat

    var animatableData: CGFloat {
        get { length }
        set { length = newValue }
    }

    func body(content: Content) -> some View {
        // ADR 0011 D401
        let whole = length.rounded()
        switch axis {
        case .horizontal: content.frame(width: whole, alignment: .bottomLeading)
        case .vertical: content.frame(height: whole, alignment: .bottomLeading)
        }
    }
}
