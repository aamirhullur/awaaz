import AppKit
import SwiftUI

/// The pill, then the card: one continuous rounded rectangle of radius 16 at two sizes, so growth
/// is width and height only and never passes through a circle. The content is laid out at the
/// card's width from the first frame and the panel clips it while it grows, so nothing reflows.
/// Appears with a fade, a scale from 0.96 and a blur, anchored at the bottom; leaves by dispatch
/// toward where the words went. The panel turns every click into a drag of the card
/// (`PreviewPanel.sendEvent`), so a button added here would never fire; the notice's one button
/// and a carried take's Done are hit-tested by the panel before the drag.
struct PreviewView: View {
    let model: PreviewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme
    /// How wide esc and Done are, so the bar under a carried take stops short of them.
    @State private var carryActionsWidth: CGFloat = 0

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
            // While a take is carried and the pointer is on the card, the card fades and lets
            // clicks through to the box under it; Done, drawn over it, stays solid.
            .opacity(model.standsAside ? Brand.Panel.asideOpacity : 1)
            .overlay(alignment: .bottomTrailing) {
                if model.shownPhase.isCarrying, model.shownPhase.notice == nil {
                    CarryActions(model: model)
                        .frame(height: Brand.Panel.captionRowHeight)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.width
                        } action: { width in
                            carryActionsWidth = width
                        }
                        .padding(.trailing, Brand.Panel.paddingHorizontal)
                }
            }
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
            .opacity(model.dispatchOpacity)
            .opacity(model.isPresented ? 1 : 0)
            .scaleEffect(
                model.isPresented || reduceMotion ? 1 : Brand.Panel.showScale, anchor: .bottom
            )
            .blur(radius: model.isPresented || reduceMotion ? 0 : Brand.Panel.showBlur)
    }

    /// A solid surfaceElevated, not glass: Liquid Glass sets its luminance from what is behind
    /// it, so over a white page the dark pill turned mid-grey with white text on it, whatever
    /// the tint, and the window behind bled through its edge. The keylines and shadows carry
    /// the shape where the surface and the background share a tone.
    @ViewBuilder private var surfaced: some View {
        if let notice = model.shownPhase.notice {
            // The notice takes the card's width, its keys and button at the far edge.
            PreviewNoticeView(notice: notice, model: model)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: model.cardWidth, alignment: .leading)
                .clipShape(shape)
                .background(Brand.Color.surfaceElevated, in: shape)
        } else {
            content
                .frame(width: panelWidth, height: panelHeight, alignment: .bottomLeading)
                .overlay(alignment: .bottom) {
                    if model.shownPhase.isCarrying, let start = model.carryStartedAt {
                        CarryMeter(start: start, duration: PreviewPhase.carryDuration.seconds)
                            .padding(.leading, Brand.Panel.paddingHorizontal)
                            // It stops short of esc and Done: run under them, it met Done's
                            // bottom edge and read as the button sitting on the line (2026-11-12).
                            .padding(
                                .trailing,
                                Brand.Panel.paddingHorizontal + carryActionsWidth
                                    + Brand.Panel.carryMeterGap
                            )
                            .padding(.bottom, Brand.Panel.carryMeterBottom)
                    }
                }
                .clipShape(shape)
                .background(Brand.Color.surfaceElevated, in: shape)
        }
    }

    /// Text block over the caption row, always at the card's width.
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            PreviewTextBlock(
                text: model.text, isRunning: isRunning, height: model.textHeight
            ) { natural in
                if natural != model.textHeight {
                    model.textHeight = natural
                }
            }
            PreviewCaptionRow(
                model: model, slotWidth: slotWidth, isRunning: isRunning, rowWidth: rowWidth,
                showsHint: model.isCard)
        }
        .padding(.top, Brand.Panel.textTop)
        .padding(.horizontal, Brand.Panel.paddingHorizontal)
        .frame(width: model.cardWidth, alignment: .leading)
    }

    private var badgeTransition: AnyTransition {
        reduceMotion
            ? .opacity : .scale(scale: Brand.Panel.lockBadgeScale).combined(with: .opacity)
    }

    private var badgeAnimation: Animation {
        reduceMotion ? Brand.Motion.Reduced.stateSwap : Brand.Motion.lockBadge
    }

    /// The pill is as wide as its indicator and caption; the card is the card width.
    private var panelWidth: CGFloat {
        guard !model.isCard else { return model.cardWidth }
        let indicator: CGFloat =
            switch model.shownPhase.indicator {
            case .trace: slotWidth + Brand.Panel.caretGap + Brand.Panel.caretWidth
            case .inserted, .clipboard, .error: Brand.Panel.indicatorSymbolSize
            }
        let actions = model.shownPhase.isCarrying ? Brand.Panel.carryActionsWidth : 0
        let width =
            2 * Brand.Panel.paddingHorizontal + indicator + Brand.Panel.indicatorGap
            + Self.captionWidth(model.caption) + actions
        return min(width.rounded(.up), model.cardWidth)
    }

    /// The pill is the caption row; the card adds the text block and the space above it.
    private var panelHeight: CGFloat {
        guard model.isCard else { return Brand.Panel.captionRowHeight }
        return Brand.Panel.textTop + min(model.textHeight, PreviewTextBlock.maxHeight)
            + Brand.Panel.captionRowHeight
    }

    private var slotWidth: CGFloat {
        model.isCard ? Brand.Panel.traceSlotMaxWidth : model.levels.pillSlotWidth
    }

    private var rowWidth: CGFloat {
        model.cardWidth - 2 * Brand.Panel.paddingHorizontal
    }

    /// The clocks run while a take is on screen and stop once the panel has gone.
    private var isRunning: Bool {
        model.isPresented || model.phase != .idle
    }

    private var dispatchScale: CGFloat {
        1 - (1 - Brand.Panel.dispatchScale) * model.dispatchProgress
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Brand.Panel.cornerRadius, style: .continuous)
    }

    /// The caption's width in the panel caption style, for the pill to hug it.
    private static func captionWidth(_ caption: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: Brand.Font.Size.panelCaption, weight: .medium)
        let attributed = NSAttributedString(
            string: caption,
            attributes: [.font: font, .kern: Brand.Font.Tracking.panelCaption])
        return attributed.size().width.rounded(.up)
    }
}

/// The bar under a carried take: full when the carry starts, empty when it ends and the take is
/// left on the clipboard. Under Reduce Motion it steps once a second instead of gliding.
struct CarryMeter: View {
    let start: Date
    let duration: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: start, by: reduceMotion ? 1 : 1.0 / 30)) { context in
            let left = min(1, max(0, 1 - context.date.timeIntervalSince(start) / duration))
            GeometryReader { proxy in
                Capsule(style: .continuous)
                    .fill(Brand.Color.textTertiary)
                    .frame(width: proxy.size.width * left)
            }
        }
        .frame(height: Brand.Panel.carryMeterHeight)
        .background(Capsule(style: .continuous).fill(Brand.Color.separator))
        .accessibilityHidden(true)
    }
}

/// Esc and Done at the end of a carried take's caption row. Done is drawn, not a control, as the
/// notice's button is: it reports its frame and the panel runs it (`PreviewPanel.sendEvent`).
struct CarryActions: View {
    let model: PreviewModel
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
            Text("esc")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(hintColor)
                .padding(.horizontal, 3)
                .frame(minWidth: 15, minHeight: 15)
                .overlay {
                    RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
                        .strokeBorder(Brand.Color.separator, lineWidth: 1)
                }
                .opacity(model.standsAside ? Brand.Panel.asideOpacity : 1)
                .accessibilityHidden(true)
            Text("Done")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Brand.Color.surface, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Brand.Color.separator, lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.05), radius: 0.5, y: 1)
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
        }
        .fixedSize()
    }

    private var hintColor: Color {
        contrast == .increased ? Brand.Color.textSecondary : Brand.Color.textTertiary
    }
}
