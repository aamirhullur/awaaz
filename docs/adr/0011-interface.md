# ADR 0011: Interface

Status: accepted.

Context: How the window, pages, pill and menu look and move: Brand tokens, components, Today, Takes, Onboarding and the preview pill. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0011 Dn`, where the comment was.

## Decisions

### D1. Preview demo holds each state

Where: `Sources/Awaaz/App/AppState.swift` (AppState.cyclePreviewDemo)

Steps the preview through every state with sample text; the debug menu item. Each state stays up until the next click, the terminal ones included; the click after the last state hides the panel. A real take puts the holds back.

### D2. Views never hold literal style values

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand+App.swift extensions)

Values beyond the core tokens in Brand.swift, kept here so views never hold literals.

### D3. Pill shadow 26 and 60 percent

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Panel.shadowOpacity)

Shadow opacity: 26 percent black in light, 60 percent in dark. The pill sits over whatever the person is dictating into, a white page as often as a black terminal, and at 18 percent it vanished on white.

### D4. Tight contact shadow under panel edge

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Panel.contactShadowOpacity)

A second, tight shadow under the panel's edge, so the shape reads even where the soft shadow is lost in the background: 12 percent black in light, 35 percent in dark.

### D5. Panel edge is two hairlines

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Panel.outerEdge)

The edge is two 1 pt hairlines, a dark one just outside the shape and a light one just inside, so one of them shows whatever is behind: the paper surface meets a white page as often as a black window, and an edge in the surface's own tone (separator at 50 percent, the earlier edge) drew nothing on the one that matched it. The dark line is stronger in dark, where the surface is dark and it is the light line that carries the shape over black.

### D6. Outer hairline 18 percent in light

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Panel.outerEdgeLight)

The outer dark hairline in light: 18 percent, the tone of a system menu's border.

### D7. Outer hairline 50 percent in dark

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Panel.outerEdgeDark)

The outer dark hairline in dark: 50 percent, so the pill has an outline over a light page.

### D8. Inner hairline 50 percent in light

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Panel.innerEdgeLight)

The inner light hairline in light: 50 percent, a lifted rim on a paper surface.

### D9. Inner hairline 14 percent in dark

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Panel.innerEdgeDark)

The inner light hairline in dark: 14 percent, the rim a system menu has over black.

### D10. Ring makes the lock badge sit on the edge

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Panel.lockBadgeRing)

The ring in the panel's own surface around the badge, so it reads as an object on the edge.

### D11. Mic hint waits for the grow spring

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Motion.hintReveal)

The microphone hint fading in once the pill has grown into the card: a 160 ms ease, held back until the grow spring has nearly settled so it arrives with the card rather than ahead of it.

### D12. Window motion limited to six bridges

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Motion window motion)

The window's motion, chosen from live prototypes: six state bridges and the Granted check. Page switches, selection and the list stay still.

### D13. Step change motion values

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Motion.stepChange)

A step of the first launch flow changing (16 pt slide in the direction of travel with a crossfade), and the first take's field settling into the done step: the panelShow values.

### D14. Fade is color and opacity only

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Motion.fade)

Color and opacity only, the skill's ease-out: the progress fill, the key flip's glyph and copy, the Globe card.

### D15. Lock badge fades, no bounce

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Motion.lockBadge)

The lock badge arriving as a double tap locks the take and leaving when the lock ends: opacity and a scale from 0.9 on the fade curve, no pulse or bounce, since the lock comes from a key and the pill appears many times a day.

### D16. Day line arrives from 12 pt

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Motion.dayChange)

The Takes day line arriving from 12 pt on the arrow's side as the old one fades; the title, chips and meta line crossfade.

### D17. Mac's own microphone is not shown in rows

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Symbol.takeMicrophone)

A take heard on any other microphone, in its detail's microphone line, and in its History row's meta line unless it was the Mac's own.

### D18. Page title matches the system navigation title

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Font.pageTitle)

The size the system draws a navigation title at: 15 pt semibold. The Takes header's day arrows are drawn at it.

### D19. Fix bar height leaves out the arrow

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.FixBar.height)

The pill's height, the arrow not included.

### D20. Fix bar arrow base derived from mockup

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.FixBar.arrowWidth)

The arrow's base, the diagonal of the mockup's 10 pt turned square.

### D21. Fix bar never covers selected words

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.FixBar.gap)

Between the arrow's tip and the selected words, which the bar never covers.

### D22. Arrow tip stays on the pill's straight edge

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.FixBar.arrowInset)

The arrow tip's least distance from either end, so it stays on the straight part.

### D23. Menu take line capped at 210 pt

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.MenuBar.takeLineWidth)

The widest the menu's Last take line may draw at the menu font: the mockup's 250 pt menu less the item's leading inset and trailing padding, so the line never pushes it wider. Only a call named by the calendar can, while it records (D423).

### D24. Main window opens at 980 by 680

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Window.mainDefaultSize)

The one window's size at first launch, the mock's.

### D25. Permission rows 48 pt, not 56

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Window.permissionRowHeight)

Permission row minimum height. The brand says 56, but 56 pt rows and the gaps it lists do not fit its 440 pt window; brand.html draws the rows at this height, so this wins.

### D26. Percent column fixed so bar holds still

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Window.downloadPercentWidth)

Room for "100%" beside the bar, so the bar holds still as the number grows.

### D27. Shared controls for every surface

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand+Controls.swift extensions)

The shared controls every surface uses, so the window, its Settings page and every sheet read as one product: buttons, fields, groups, form rows and segmented controls.

### D28. Floating bar lighter and edged harder

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.Color.floating)

A bar floating over a page's content, the commands on several selected takes: lighter than a card and edged harder, so it reads over the takes that scroll under it.

### D29. One button style everywhere

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.Control)

Buttons: one height, one radius, three kinds, the same in a page, a card and a sheet.

### D30. No press scale under Reduce Motion

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.Button press scale)

The scale while pressed; none under Reduce Motion.

### D31. Button press shares the mini pill press

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.Button press animation)

The press, ease-out over 120 ms, the mini pill's press.

### D32. Focus ring at 45 percent accent

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.Field.focusRingOpacity)

The focus ring's opacity of the accent, as macOS draws its own.

### D33. Card rows keep 44 pt minimum

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.Card.rowMinHeight)

A row's least height, so a row without a line under its title still reads as one.

### D34. One sheet container for every dialog

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.Sheet)

Sheets and confirmations: one container for every dialog.

### D35. Dictionary drops Source column when narrow

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.dictionaryTrailingMinListWidth)

The narrowest a Dictionary list keeps its Source or Why column at; narrower, as at the window's least width, the column goes and the pairs keep the room, the line still in the row's help and its VoiceOver label.

### D36. Remove All label shortens when narrow

Where: `Sources/Awaaz/Brand/Brand+Controls.swift` (Brand.dictionaryRemoveAllFullMinWidth)

The narrowest the Dictionary's tabs keep Remove All Learned Words... in full beside them at; narrower, as at the window's least width, the button reads Remove All...

### D37. Journal row padding aligns time with header

Where: `Sources/Awaaz/Brand/Brand+Journal.swift` (Brand.Journal.rowPadding)

A row's side padding; the list insets its rows by the page margin less this, so a take's time lines up with the page header.

### D38. Actions gutter after take text

Where: `Sources/Awaaz/Brand/Brand+Journal.swift` (Brand.Journal.actionsGutter)

Kept clear after a take's text, which otherwise runs the row's width, so the hover actions at the top trailing corner never cover its first line.

### D39. Closed take matches open leading

Where: `Sources/Awaaz/Brand/Brand+Journal.swift` (Brand.Journal.textLineSpacing)

Added to a closed take's 15 pt lines, for the 22 pt leading the open text has.

### D40. Closed take text sits where open text does

Where: `Sources/Awaaz/Brand/Brand+Journal.swift` (Brand.Journal.textInset)

Above and below a closed take's text, so it sits where the open text does.

### D41. Quiet rule shorter than day header

Where: `Sources/Awaaz/Brand/Brand+Journal.swift` (Brand.Journal.quietHeight)

The quiet rule's height, kept under a day header's so it never reads as a take.

### D42. Selection bar shadow heavy for dark mode

Where: `Sources/Awaaz/Brand/Brand+Journal.swift` (Brand.Journal.selectionBarShadowOpacity)

The bar's shadow opacity of black, heavy enough to show on the dark page.

### D43. Paste again caption holds 3 seconds

Where: `Sources/Awaaz/Brand/Brand+Missed.swift` (Brand.Timing.pasteAgainNoteHold)

How long Paste again's caption stays under the take: long enough to read a sentence.

### D44. Onboarding insets clear the traffic lights

Where: `Sources/Awaaz/Brand/Brand+Onboarding.swift` (Brand.Window.onboardingInsets)

Content insets: the traffic lights sit in the top 40 pt, then the 40 pt side margins.

### D45. Welcome icon 88 pt for 72 pt plate

Where: `Sources/Awaaz/Brand/Brand+Onboarding.swift` (Brand.Window.onboardingIconSize)

The icon image on the welcome step. The icns carries the macOS grid's margin (824 of 1024), so an 88 pt image shows the 72 pt plate the mockup draws.

### D46. Icon gaps measure from the plate

Where: `Sources/Awaaz/Brand/Brand+Onboarding.swift` (Brand.Window.onboardingIconMargin)

The transparent margin around the plate in that image, so gaps measure from the plate.

### D52. Wordmark lines up with sidebar row icons

Where: `Sources/Awaaz/Brand/Brand+Shell.swift` (Brand.Sidebar.wordmarkPadding)

The wordmark's inset: in line with the rows' icons, and room under it.

### D53. DEV tag takes the Dev icon's blue

Where: `Sources/Awaaz/Brand/Brand+Shell.swift` (Brand.Sidebar.tag)

DEV after the wordmark in Awaaz Dev: 9.5 pt SF Mono semibold in the slate blue of the Dev icon's tile, on a capsule of the same blue at a low opacity.

### D54. No mini pill press scale under Reduce Motion

Where: `Sources/Awaaz/Brand/Brand+Shell.swift` (Brand.MiniPill.pressedScale)

The pill's scale while pressed; none under Reduce Motion.

### D55. Plain List margin taken off row inset

Where: `Sources/Awaaz/Brand/Brand+Shell.swift` (Brand.listMargin)

What a plain List keeps clear at its sides on its own, taken off its rows' inset.

### D57. Hour labels kept inside the trace

Where: `Sources/Awaaz/Brand/Brand+Today.swift` (Brand.Today.hourLabelHalfWidth)

Half the widest hour label, to keep the end labels inside the trace.

### D58. Burst width capped at 120 pt

Where: `Sources/Awaaz/Brand/Brand+Today.swift` (Brand.Today.burstMaxWidth)

The widest burst, so one long take does not cover an hour.

### D59. Today row bleeds by its padding

Where: `Sources/Awaaz/Brand/Brand+Today.swift` (Brand.Today.rowPadding)

A row's inner padding; the row bleeds by as much so its text lines up with the label.

### D60. Row line spacing gives the mockup's leading

Where: `Sources/Awaaz/Brand/Brand+Today.swift` (Brand.Today.rowLineSpacing)

Added to a row's 13 pt lines, for the mockup's 1.45 leading.

### D61. Brand accent only for brand highlights

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Color.accent)

Brand-owned highlights only; standard controls keep the system accent.

### D62. Dynamic color provider is nonisolated

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Color.appearance)

A color that follows the appearance, the one way every dynamic color is made. AppKit resolves it on whichever thread reads it, an accessibility query off the main thread included, so the provider is nonisolated and holds only the two colors: a main actor provider traps off the main thread (2026-10-28: Awaaz crashed twice that way).

### D63. Spacing aligns to a 4 pt grid

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Spacing)

Spacing scale in points; everything aligns to 4 except the 2 pt hairline step.

### D64. All corner radii are continuous

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Radius)

Corner radii in points; all corners are continuous.

### D65. WordMotion duration is in seconds

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.WordMotion.duration)

Seconds one word's change takes.

### D66. WordMotion stagger is in seconds

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.WordMotion.stagger)

Seconds between the start of one word and the next.

### D67. Panel appears with scale, blur, bottom anchor

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.panelShow)

Panel appears: opacity, scale 0.96 to 1 and blur, anchored at the bottom centre.

### D68. Panel grow animates size only

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.panelGrow)

Every height change of the card as lines are added, size only. The swap between pill and card is D390, where each side moves on its own spring.

### D69. Row swap timing and its test

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.rowSwap)

How one element of the caption row replaces another: the old one fades out with a 2 pt blur over 90 ms, and 60 ms in, once it is under 30%, the new one rises 4 pt and fades in on stateSwap, unblurring. RowSwapTests holds the two never both legible.

### D70. Trace scrolls linearly, one point per bucket

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.trace)

The trace scrolls one point per 80 ms bucket, linearly, so sound flows into the caret.

### D71. Trace level spring slightly under-damped

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.traceLevel)

The trace's newest point following the level, slightly under-damped so it feels driven by sound.

### D72. Firming words animate color only, left first

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.textFirm)

Volatile words firming to textPrimary one after another from the left; color only.

### D73. New words fade in, not pop

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.textArrive)

A word the recogniser adds while the person talks, fading in where it used to pop, the next word in a batch just behind it; opacity only.

### D74. Transcript leaves word by word, opacity only

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.textSettleOut)

The transcript leaving word by word as the writer starts replacing it; opacity only.

### D75. Written words arrive word by word, opacity only

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.textSettleIn)

Written words arriving word by word as tokens land; opacity only.

### D76. Dispatch shrinks card toward the insertion point

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.dispatch)

On inserted, the card shrinks to Panel.dispatchScale toward the insertion point while it fades, over Timing.dispatch.

### D77. Stand aside is opacity only

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.standAside)

The card standing aside for the box under it while a take is carried, and back; opacity only, so it is the same under Reduce Motion.

### D78. Caret blink value is half a cycle

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.caretBlink)

One half of the caret blink cycle while the writer runs.

### D79. Reduce Motion keeps the trace moving

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.Reduced)

Reduced-motion equivalents; nothing slides, scales or blurs, but the trace still moves.

### D80. Reduced motion keeps a short height ease

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.Reduced.panelGrow)

A short ease so a height change does not jump.

### D81. Reduced trace still scrolls, no level spring

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.Reduced.trace)

The trace still scrolls linearly; its newest point takes the level without a spring.

### D82. Reduced motion keeps the caret solid

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.Reduced.caretBlink)

The caret does not blink; callers keep it solid in Brand.Color.writing.

### D83. Pill waits 150 ms after key down

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Timing.armedShowDelay)

Delay after hotkey down before the pill appears, so an accidental tap never shows it.

### D84. Copied reads for 1000 ms

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Timing.copiedHold)

How long the Takes toolbar's Copy reads Copied after a copy: long enough to read, short enough that the button is back before the next thing is done.

### D85. Caret blink duration is half a cycle

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Timing.caretBlink)

One half of the caret blink cycle.

### D86. Done stays solid while card stands aside

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Panel.asideOpacity)

The card's opacity while it stands aside for the box under it; Done stays solid.

### D87. Pill width reserves 94 pt for Done

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Panel.carryActionsWidth)

The room Done, with esc inside it, takes at the end of a carried take's caption row, with the gap before it, so the pill is wide enough for it.

### D88. Pill height is twice the corner radius

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Panel.pillHeight)

Pill height before any text arrives; a 32 pt rectangle with radius 16 is a capsule.

### D89. The pill is exactly the caption row

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Panel.captionRowHeight)

Caption row height, content vertically centred; the pill is exactly this row.

### D90. Panel corner radius is never animated

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Panel.cornerRadius)

Panel corner radius, shared by the pill and the card and never animated.

### D91. Card trace slot is one point per bucket

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Panel.traceSlotMaxWidth)

The widest trace slot, and the card's fixed slot: one point per bucket.

### D92. Trace point dB mapping

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Panel.tracePoint)

A trace point's height as a fraction of the slot for a bucket's RMS: 2 + 10 x clamp((dB + 50) / 40, 0, 1), over the 12 pt slot.

### D93. Caption swap fades out before in

Where: `Sources/Awaaz/Brand/RowSwap.swift` (Brand.RowSwap)

How one element of the caption row (indicator, caption, trailing hint or Done) replaces another: the old one fades out fast, then the new one arrives, so two captions are never legible at once. A symmetric crossfade drew "Copied." over "Writing" for about 100 ms in a 60 fps recording (2026-11-12).

### D94. Row swap insertion delay counts from removal start

Where: `Sources/Awaaz/Brand/RowSwap.swift` (Brand.Motion.RowSwap.insertionDelay)

Seconds the insertion waits after the removal starts.

### D95. Only the incoming caption rises

Where: `Sources/Awaaz/Brand/RowSwap.swift` (Brand.RowSwap.rise)

Points the incoming element rises; the outgoing one stays put so it never travels into the incoming text.

### D96. Blur at hidden ends of a swap

Where: `Sources/Awaaz/Brand/RowSwap.swift` (Brand.RowSwap.blur)

Blur radius at each side's hidden end, so the last and first frames of a word read as a smudge, not a second legible word.

### D97. One button style, four kinds

Where: `Sources/Awaaz/Components/AwaazButtonStyle.swift` (AwaazButtonStyle)

The one button of the app, the mock's .btn: a 28 pt lifted pill with a hairline (secondary), the system accent filled (primary, the one action a sheet exists for), or the secondary chrome with the title in danger (destructive, a button that asks before it deletes) and danger filled (the button in a confirmation that deletes). A press scales it to 0.97 over 120 ms ease-out, never under Reduce Motion; keyboard focus keeps the system focus ring.

### D98. Button symbols smaller than titles, per mock

Where: `Sources/Awaaz/Components/AwaazButtonStyle.swift` (SymbolTitleLabelStyle)

A symbol before the title at the button's own gap, smaller than the title, as the mock's 13 pt symbols sit beside its 13 pt titles.

### D99. Icon button follows the mock's .ib style

Where: `Sources/Awaaz/Components/AwaazButtonStyle.swift` (AwaazIconButtonStyle)

A borderless symbol button, the mock's .ib: textSecondary on nothing, a hover wash, the same press as every button.

### D100. Secondary style for every non-primary action

Where: `Sources/Awaaz/Components/AwaazButtonStyle.swift` (ButtonStyle.awaaz)

The secondary button: every action that is not the one a sheet exists for.

### D101. One primary button per sheet

Where: `Sources/Awaaz/Components/AwaazButtonStyle.swift` (ButtonStyle.awaazPrimary)

The primary button: Add, Save, the one action a sheet exists for.

### D102. Destructive style for buttons that ask first

Where: `Sources/Awaaz/Components/AwaazButtonStyle.swift` (ButtonStyle.awaazDestructive)

A button that asks before it deletes: Delete All..., Remove All Learned Words...

### D103. Prominent destructive only inside confirmations

Where: `Sources/Awaaz/Components/AwaazButtonStyle.swift` (ButtonStyle.awaazDestructiveProminent)

The button in a confirmation that deletes.

### D104. Card row title labels its control

Where: `Sources/Awaaz/Components/AwaazCard.swift` (SettingRow)

One row of a card: an optional leading symbol, the title with a line under it, and a control at the trailing end, the mock's .formrow. A toggle's or a picker's own label is hidden, the row's title is its label for VoiceOver.

### D105. Segmented choice changes without slide

Where: `Sources/Awaaz/Components/AwaazSegmented.swift` (AwaazSegmented)

The segmented control, the mock's .seg: the options on a deep well, the chosen one lifted on the control fill. A choice changes at once, with no slide, since it is made often. Each option is a button VoiceOver reads with its selected state, inside a group labelled `title`; the arrow keys move the choice while the control has focus.

### D106. Destructive sheet action never takes Return

Where: `Sources/Awaaz/Components/AwaazSheet.swift` (AwaazSheet)

The one dialog of the app: a title, an optional line under it, the body, and the buttons at the trailing end of the footer, Cancel then the action, on the paper background. Escape cancels. Return confirms when the action is the primary kind and enabled; a destructive action never takes Return, so a deletion is always a click or Space on the button. The sheet itself comes and goes with the system's sheet motion, which follows Reduce Motion.

### D107. Page search lives in header, not toolbar

Where: `Sources/Awaaz/Components/PageSearchField.swift` (PageSearchField)

A page's search, in its header rather than the window's toolbar: the app's one field with a magnifying glass. The Dictionary's filters every tab and the Takes page's every take. Command F puts the focus in it and Escape empties it.

### D108. Search glass carries Command F

Where: `Sources/Awaaz/Components/PageSearchField.swift` (PageSearchField.body)

The glass carries Command F, so the shortcut lives on a control in view.

### D109. Fix bar never takes the focus

Where: `Sources/Awaaz/FixAWord/FixBarHost.swift` (FixBarHost)

The Fix bar as AppKit places it: a view the size of the bar and its shadows that answers clicks only on the pill and never takes the focus, so the text view keeps its selection active and the popover opens from it as it does from Return. Pressing it calls `onPress`.

### D110. Fix bar drawn hidden once before fade

Where: `Sources/Awaaz/FixAWord/FixBarHost.swift` (FixBarHost.show)

Moves the bar to `bar`, the pill and arrow's frame in the superview, and fades it in. The first time it is drawn hidden once before it fades in, so the fade plays.

### D111. Fix bar placement uses y-down text view space

Where: `Sources/Awaaz/FixAWord/FixBarPlacement.swift` (FixBarPlacement)

Where the Fix bar sits over a selection, in a space whose y grows downward (the text view's): centred on the selection just above it, its arrow pointing down at the words, or just below with the arrow pointing up when there is no room above; kept inside the pane's width, the arrow still on the selection's centre.

### D112. Fix bar gap and arrow inset reasons

Where: `Sources/Awaaz/FixAWord/FixBarPlacement.swift` (FixBarPlacement.init)

- Parameters: - selection: The selected words' rectangle. - size: The bar with its arrow. - bounds: What the pane shows; the bar stays inside its top and its width. - gap: Between the arrow's tip and the selection, so the words stay uncovered. - margin: Kept from the pane's sides. - arrowInset: The least distance of the arrow tip from either end of the bar, so the arrow stays on the straight part of the pill.

### D113. Fix bar fade, scale and shadow margin

Where: `Sources/Awaaz/FixAWord/FixBarView.swift` (FixBarView)

The Fix bar: the pencil and the word Fix in a pill on the panel's surface, with its double keyline and shadows, and an arrow at the selected words. It fades in and out on the fade motion, opacity and a very small scale from the arrow's tip; under Reduce motion the scale is dropped. Laid out inside `Brand.FixBar.shadowMargin` on every side so the shadows are drawn.

### D114. Fix bar keylines straddle the edge

Where: `Sources/Awaaz/FixAWord/FixBarView.swift` (FixBarView.surface)

The pill and arrow as one shape: the dark keyline just outside it, the surface, then the light keyline just inside, each keyline half of a stroke on the edge.

### D115. Fix bar arrow overlaps pill by 1 pt

Where: `Sources/Awaaz/FixAWord/FixBarView.swift` (FixBarShape.path)

The base runs a point into the pill so the two join without a seam.

### D116. Take text height measured with its own layout

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (FixableTextView.height(forWidth:))

The height the text needs at `width`, every line at the take text's leading. Measured with a layout of its own: the view's layout manager answers for its previous width when asked right after its container changes.

### D117. Cmd+C copies the selection before whole take

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (FixableTextView.performKeyEquivalent)

Cmd+C copies the selected words, ahead of the toolbar's Copy of the whole take.

### D118. Context menu copied before adding Always write

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (FixableTextView.menu(for:))

A copy, since the text view's menu can be a shared default.

### D119. Fix mark is a sibling view under text

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (TakeTextHost)

The take text over the mark that shows which words a fix just changed. The mark is a view under the text view, which draws no background, so it sits under the glyphs like a selection and the words stay legible; being a sibling of the text, it scrolls with it. The host also puts up the Fix bar over words selected with the mouse, in the detail's scroll view so it can sit over the lines around the text, and takes it down when the selection goes.

### D120. Width change clears the fix mark and bar

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (TakeTextHost.setFrameSize)

A new width wraps the lines again, so the mark and the bar would be on other words.

### D121. Fix mark fades by opacity only

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (TakeTextHost.markFix)

Marks `range` of the text in the selection colour, holds it for the Inserted state's hold, fades it out with the fix mark's ease and removes it. Opacity only, so Reduce motion leaves it as it is.

### D122. Fix mark fade fills backwards

Where: `Sources/Awaaz/FixAWord/FixableTextView.swift` (TakeTextHost.markFix)

Fully drawn through the hold, before the fade begins.

### D123. Day swipe watches scrolls only over header

Where: `Sources/Awaaz/History/DaySwipe.swift` (DaySwipe)

Turns a two-finger horizontal swipe over the Takes header into a move of one day. A local event monitor watches scroll events only while the pointer is over the header, and each gesture moves at most one day.

### D124. Day swipe reports -1 previous, 1 next

Where: `Sources/Awaaz/History/DaySwipe.swift` (DaySwipe.start)

Starts watching; `move` receives -1 for the previous day and 1 for the next.

### D125. Swipe left shows the next day

Where: `Sources/Awaaz/History/DaySwipe.swift` (DaySwipe.step(forTravel:))

The day a swipe of `travel` points moves to, or nil while it is under the threshold. Fingers moving left (negative travel) reveal what lies to the right: the next day, 1.

### D126. New day arrives from its arrow's side

Where: `Sources/Awaaz/History/HistoryDayDirection.swift` (HistoryDayDirection)

Which way the shown day last moved. The new day arrives from that side: from the left for an earlier day, the side of the previous arrow, and from the right for a later one.

### D127. Previous day arrow hangs into margin

Where: `Sources/Awaaz/History/HistoryDayTitle.swift` (HistoryDayTitle.body)

The leading arrow hangs into the margin, so the day lines up with the other titles.

### D128. Open take layout and Paste again primacy

Where: `Sources/Awaaz/History/HistoryDetailView.swift` (HistoryDetailView)

The open take, inside its row's card: the final text, selectable so words can be fixed, with a line under it for each thing learning from fixes or the dictionary did to it; the same line the closed take has, app, length and Did not land; what it heard, where that differs in its words; the player; and the take's actions, Paste again (primary when it did not land), Copy, Fix a word and Delete. Opened by the menu's Fix a Word, and until the first fix is made, a hint under the text says what to do.

### D129. Narrow take actions drop symbols first

Where: `Sources/Awaaz/History/HistoryDetailView.swift` (HistoryDetailView.body)

In a row too narrow for them, the buttons drop their symbols rather than cut their titles short.

### D130. Copied swap is a 160 ms crossfade

Where: `Sources/Awaaz/History/HistoryDetailView.swift` (HistoryDetailView.actions)

A crossfade on the fade motion, 160 ms ease-out, not the symbol's own replace choreography, which takes three times that and read as slow.

### D131. Play toggle reads selection from the model

Where: `Sources/Awaaz/History/HistoryDetailView.swift` (HistoryDetailView.toggle)

Plays or pauses the selected take, read from the model now rather than from `row`: the space shortcut's action can be the one SwiftUI installed for an earlier selection, which played the first take shown whatever was selected (seen 2026-09-24).

### D132. Quiet rules only in an unfiltered day

Where: `Sources/Awaaz/History/HistoryEntry.swift` (HistoryModel.entries)

The day's takes, newest first, with a quiet rule between two an hour or more apart when `showingQuiet`; a filtered or searched list leaves the rules out, since its takes are no longer neighbours.

### D133. Takes filter is a custom button with NSMenu

Where: `Sources/Awaaz/History/HistoryFilterMenu.swift` (HistoryFilterMenu)

The Takes header's filter, a button in the app's own chrome that opens a menu: All apps, then one choice per app used on the shown day with its count, then Did not land when any of the day's takes did not. It narrows the list.

### D134. Menu item keeps its action alive

Where: `Sources/Awaaz/History/HistoryFilterMenu.swift` (MenuAction)

What a menu item runs: a closure behind a target and action. The item keeps it alive as its represented object.

### D135. Takes header collapses in three tiers

Where: `Sources/Awaaz/History/HistoryHeaderLayout.swift` (HistoryHeaderLayout)

The Takes header's row, over three views in this order: the day, the filter and the search. With room, one row, the day leading and the filter and the search trailing, bottoms aligned, the search at its full width; with less, the search at its narrow width; with less still, the day over a second row of the filter and the search filling the rest. The day and the filter are never squeezed, except a title wider than the header itself, such as a call's from the calendar (D423).

### D136. Heard text drawn like the Dictionary's heard word

Where: `Sources/Awaaz/History/HistoryHeard.swift` (HistoryHeard)

What an open take heard, shown only where it differs in its words from what was written: the words as heard in mono in a well, the ones that were changed struck through in the voice's amber, as the Dictionary draws a heard word.

### D137. Takes header is its own view, one Layout

Where: `Sources/Awaaz/History/HistoryJournalHeader.swift` (HistoryJournalHeader)

The Takes page's header, a view of its own so the day, its numbers and the search redraw without the list under them: scrolling the list moves the shown day, and that must not cost the list an update. Its three arrangements are one `HistoryHeaderLayout` over the same three views, not a `ViewThatFits`, which builds every arrangement again whenever the window asks for its smallest size, as it does on each row the list lays out (measured 2026-10-07: nearly half the cost of scrolling the list).

### D138. Header search yields before the day name

Where: `Sources/Awaaz/History/HistoryJournalHeader.swift` (HistoryJournalHeader.content)

The search narrows, then moves under the day with the filter, before the day's name is cut short.

### D139. Paste again caption wraps, never truncates

Where: `Sources/Awaaz/History/HistoryMissedMarker.swift` (HistoryMissedNote)

Paste again's caption under a take's line, for a moment, when the text went on the clipboard or nowhere. It wraps rather than losing its end in a narrow column.

### D140. HistoryModel owns the shared selection and day

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel)

The takes the History window shows, read from the store newest first and refreshed after every stored take, plus the one selection and the shown day that the header, its filter and the list all share.

### D141. History derived rows recomputed only on change

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.filteredRows)

Rows after the chip and the search, newest first. Kept, with `sections` and the quiet between takes, and worked out again only when the takes, the chip, the search or the shown day change: the list reads them on every update, and an update that changed none of them leaves the list alone.

### D142. Empty section for a shown day without takes

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.sections)

The list's day sections, newest first, with an empty section for the shown day when it has no takes so the list can say so.

### D143. History reload always reaches start of today

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.depth, HistoryModel.reloadAfterTake, HistoryModel.wholeReadDay, HistoryModel.derivesFrom), `Sources/AwaazStore/TakeStore.swift` (TakeStore.countTakes(since:)), `Tests/AwaazTests/HistoryStoredTakeTests.swift`, `Tests/AwaazTests/OverlappingTakesTests.swift`

How far back the list has been taken, by its end or by the header's day; nil while it holds the newest takes only. Every reload reads back to here, and always to the start of today, so the Today page has the whole day however long it is.

A stored take keeps those rows and does not read them again (`reloadAfterTake`). Until 2026-12-25 it did, on the main thread and with the window closed too, so after one look at an old take every later take cost 143 ms with 3,220 rows and 1.4 s with 38,020, until Delete All or a relaunch. Now the takes that started with the newest row or after it are read, in the store's own order, and put in place of the rows that started then; the days from that row's day on are worked out again (`derivesFrom`), and the older ones stay as they are.

That is right only when nothing else changed, so everything else reads the whole list: a fix, a delete, an undo, a late receipt, a prune, a changed fix outcome. So does a stored take during a search, on another day than the last whole read (`wholeReadDay`, which a failed read clears), or with no more rows than `limit`, where the list drops its last row and the whole read is short. So does one that is not among the takes just read, since an older one may have been listed before its late receipt was written: two takes saved together can be heard of in either order. And so does one after which the store does not count as many takes back to the oldest row as the list would hold, which finds a take stored out of order, or one stored or deleted by something that did not say so. HistoryStoredTakeTests puts a mixed run of changes through one model that reads this way and one that always reads the whole list, and compares them after each change.

OverlappingTakesTests does the same with two overlapping takes through the real take code. The coordinator saves a take through a part, `Parts.save`, so a test can hold one take's save before it starts or after it ends (`HeldSaves`); the app always uses the default, the save itself. In `aReceiptOnAnOlderTakeAlreadyListedShows` the older take is saved and the newer one lists it before the older one's late receipt is written; it is the one order the count alone does not catch. A named pipe in place of the take's audio does not hold a save: Foundation refuses to read one.

### D144. Search reads older matches from the store

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.found, HistoryModel.find, HistoryModel.list, HistoryModel.everyMatch, HistoryModel.stillFound), `Sources/Awaaz/History/HistoryJournalHeader.swift` (HistoryJournalHeader.meta), `Sources/Awaaz/Brand/Brand.swift` (Brand.Timing.searchIsSlow), `Sources/AwaazStore/TakeStore.swift` (TakeStore.takes(_:matching:before:)), `Tests/AwaazTests/HistoryModelTests.swift` (thePageKeepsTheLastAnswerUntilTheNextOneOrASlowSearch, aSearchTypedOverNeverShowsItsAnswer, aLongerWordNarrowsACompleteAnswerWithoutTheStore, aPageOfMatchesIsNotTakenForAllOfThem, theEndReachedDuringASearchStillReadsTheNextPage, aChangeToAFoundTakeShowsAtOnce, aTakeSavedDuringASearchLosesNoMatch), `Tests/AwaazTests/HistorySearchChangesTests.swift`

While a search is on, the takes older than `rows` that match it, newest first, read from the store so the search covers every take and not only the listed ones.

The read runs off the main thread, in slices (ADR 0007 D99, ADR 0012 D75). Until 2026-12-24 every key waited for it on the main thread, 110 ms with 20,000 takes and 961 ms with 100,000 for a word no take holds. A key now only asks the store; a search typed over is cancelled, and its answer is never shown. Until the answer is there the page keeps the takes and the count of the last one (`listedQuery`), so it changes once for each answer, and reaching its end reads no more of them. A key first filtered the listed takes at once, and a film of the app showed what that does to a word most of whose takes are older: the page fell to one row and then filled again. When the older takes are not all read 400 ms after the last key (`searchIsSlow`), the page shows the matches known by then and the count says "so far", so a very long history never leaves another word's takes on the page for long, and "0 results" is not said for good before it is known. The list asks for the next page when its last row appears; if that happens before the answer, and the answer leaves the same row last because the chip hides what was found, the next page is read then (`endReached`), since the row does not appear again.

Once an answer holds every older match, not only a page of them, a longer search that contains it can only match some of those takes, so the model picks them in memory, by the store's own rule (ADR 0007 D99), and does not ask the store (`everyMatch`). So a rare word costs at most one search that reads to the end, and every letter after it, or back to it, costs none. The answer is forgotten whenever the listed takes are read again, since a take may have been saved, fixed or deleted.

A reload during a search, after a take is saved, fixed, deleted or put back, reads the takes on the page again by id (`stillFound`), which needs no search, so a fix shows and a deleted take goes at once, and then searches again in the background. So whatever changes in the middle of a search, a retention run included, the list ends as a fresh search would have it (`aChangeInTheMiddleOfASearchEndsAsAFreshSearchDoes`).

### D145. Filter chips busiest first, forced chip stays

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.chips)

All, then one chip per app used on the shown day, busiest first, then Did not land when any of the day's takes did not land. A chip in force stays at 0 when its takes go.

### D146. Missed badge counts from today's stats

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.missedTodayCount)

How many of today's takes did not land, for the sidebar's badge beside Takes: from `todayStats`, so takes older than the list count too. The model reads its stats and day titles again when the calendar day changes (`NSCalendarDayChanged`), so they always cover today, and leaves the listed takes and the selection as they were.

### D147. Scrolling the list does not request a scroll

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.show)

Moves the shown day to `day`; `scroll` asks the list to follow, which scrolling the list itself does not.

### D148. Quiet gaps only with every take listed

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.showsQuiet)

Whether the journal draws the quiet between takes: only with every take of the day listed, since a filter or a search leaves takes that were not neighbours.

### D149. Deleting reads fix data once for all takes

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.delete)

One read each for every take's fix outcomes and pending fixes, not one per take.

### D150. Reload only after a saved fix

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.setFinalText)

Reading the list again clears the error, so only a saved fix reads it.

### D151. Leaving search returns to the newest day

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.leaveADayOnlyTheSearchReached)

A search can open a take older than the list, which moves the shown day there. Once the search ends the list no longer reaches that day, so the newest day is shown again.

### D152. Built-in mic line omits its connection

Where: `Sources/Awaaz/History/HistoryRow.swift` (HistoryRow.microphoneKind)

How the microphone was connected, as the line names it; nil for the built-in one, whose name already says so.

### D153. Section day doubles as header scroll id

Where: `Sources/Awaaz/History/HistorySection.swift` (HistorySection.day)

The day's midnight, which is also the header's scroll id.

### D154. Scroll tracking is not redraw state

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.scrolling)

The rows on screen and whether the list leads the shown day: written on every row that scrolls in or out, and read by nothing drawn, so not state the page redraws for.

### D155. Takes list takes focus when page opens

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.listFocused)

Whether the list has the keyboard focus. It takes it when the page opens, so with keyboard navigation on in System Settings the arrow keys move through the takes, and the focus ring is not on the header's first arrow.

### D156. Page disappear stops playback but keeps undo

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.body onDisappear)

The page goes whenever another is shown; its undo stays until the window closes.

### D157. Takes journal is a restyled List

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.journal, HistoryView.rows, HistoryView.noTake), `Tests/AwaazUITests/TakesScrollTests.swift`

A List for its selection, keys, row motion and accessibility, drawn as the journal: no separators, no highlight of its own, each row washing itself.

Each take or quiet line is one stack with the selection tag outside it, and has no `id` of its own, so a scroll asks for the entry's id. With a bare `switch` SwiftUI cannot tell how many rows an entry makes, and it built every listed row again for every change: with 12,900 rows, over 1 s after each stored take on a GitHub runner, and about 155 ms with the stack, which builds about 430 (2026-12-26). Taking the `id` away alone changed nothing. A quiet line needs a tag for that too; it has one no take has (`noTake`) and cannot be selected.

### D158. Day headings are rows, not section headers

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.journal)

Day headings are rows, not section headers: a plain List pins a section's header and rules it off, which the journal's day names are not.

### D159. No row slide under Reduce motion

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.journal)

The list plays AppKit's own row removal and insertion inside an animated transaction, sliding the rows below over its own duration whatever the curve. Nothing slides under Reduce motion, so there the rows close up and open at once.

### D160. Newest day gets no list heading

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.dayHeading)

A later day's name and take count over its takes. The newest day has none, the page's header naming it already.

### D161. Header-driven list scroll is never animated

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.scroll)

Never animated, even when a day change asked for it: a long animated scroll would drag the shown day through every day in between.

### D162. Newest day scrolls to its first row

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView scroll request)

The newest day has no heading; its first row, or its empty line, is its top.

### D163. Delete at once with Undo until window closes

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.delete)

Deletes at once; Edit, Undo puts the takes back, selected, until the window closes. Both run in the row change motion, so the list plays its own row removal and insertion.

### D164. Copied swap is a fade under Reduce Motion

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.copy)

Copies `text`, and the Copy of `take` reads Copied for a moment, whichever way the copy was asked for: the symbol replace is a fade, so it plays under Reduce Motion too.

### D165. Export left the Takes toolbar

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.export)

Exports the take the context menu opened on, or the whole selection when it is part of it. Export left the toolbar on 2026-09-24: a per take export beside Copy and Replay read as a share button; everything at once is on the Privacy page.

### D166. Person-driven scrolling lets the list lead the day

Where: `Sources/Awaaz/History/HistoryView.swift` (HistoryView.Scrolling), `Sources/Awaaz/History/DayTracker.swift` (DayTracker), `Sources/Awaaz/Window/ListScrollWatch.swift` (ListScrollWatch), `Sources/Awaaz/Window/NextWake.swift` (NextWake)

After a jump to a day or take, row visibility follows the header until the person scrolls. A centred take can sit under a newer day's rows. The scroll view reports live mouse, trackpad and scroller movement. For keyboard navigation AppKit can move the clip without reporting live scrolling, so a bounds move in the run-loop turn of a navigation key to the table also counts. Constraining the old origin excludes automatic clamping during a resize. The next run-loop wake clears the key intent for any later relayout. ScrollViewReader can apply a jump after the next run-loop wake. An E2E trace on 2026-12-03 showed the jump's bounds move landing 26 ms after the scroll request, releasing the header and sending it back to Today.

### D167. Take line action keeps link colour

Where: `Sources/Awaaz/History/TakeLineView.swift` (TakeLineView.body)

The link keeps the link colour, so the one thing to press stands out.

### D168. Selection steps aside while fix popover open

Where: `Sources/Awaaz/History/TakeTextView.swift` (TakeTextView.Coordinator.showPopover)

The selection would draw over the mark in its inactive grey once the popover has the focus, so it steps aside to the end of the heard words.

### D169. Waveform progress is 0 to 1, nil unloaded

Where: `Sources/Awaaz/History/TakeWaveform.swift` (TakeWaveform.progress)

How far playback is, 0 to 1; nil while the take is not loaded.

### D170. Hotkey field is a capsule like recorders

Where: `Sources/Awaaz/Hotkey/HotkeyField.swift` (HotkeyField.field)

A capsule like the shortcut recorders under it.

### D171. DEV beside the menu bar icon in Awaaz Dev

Where: `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.show(_:)), `Sources/Awaaz/MenuBar/MeetingStatusLabel.swift` (MeetingStatusLabel)

Awaaz Dev's item says DEV after its icon, and after the call's capsule while one records, so the two apps' items are never confused.

### D172. Menu items carry no icons

Where: `Sources/Awaaz/MenuBar/MenuContent.swift` (MenuContent)

The menu behind the menu bar icon: a status line, the listening toggle, recording a call (D359), the last take with Copy, Undo Last Take and Fix a Word, Takes and Settings, Quit. No item carries an icon, so every title sits in one column. While a call records it opens on a right-click instead (D373).

### D173. Try-it field draws taller than its frame

Where: `Sources/Awaaz/Onboarding/OnboardingField.swift` (OnboardingField.drawnHeight)

The height the field draws at from its top edge, when it is not the height of its frame: the try-it field draws taller than the room it holds, so the landing can settle it without moving what sits under it. Nil draws the frame.

### D174. Field fill on its own flexible layer

Where: `Sources/Awaaz/Onboarding/OnboardingField.swift` (OnboardingField.body)

The fill and the edge sit behind the text in one flexible layer, so the drawn height can change on a spring while the text stays where it rests.

### D175. Onboarding flow is a pure value

Where: `Sources/Awaaz/Onboarding/OnboardingFlow.swift` (OnboardingFlow)

Where the first launch window is and what each button may do there. Pure: the model feeds it the grants, the history and the field, and it answers.

### D176. Something changed keeps rows once shown

Where: `Sources/Awaaz/Onboarding/OnboardingFlow.swift` (OnboardingFlow.keepsGlobeRow and keepsSpeechRow)

Something changed keeps a row once it has shown, so it turns to done in place rather than vanishing the moment the setting changes.

### D177. Done after landing reuses the try-it page

Where: `Sources/Awaaz/Onboarding/OnboardingFlow.swift` (OnboardingFlow.page)

The page the step is drawn on, which the step's transition keys on. The done step after a landing is the try-it page changed in place, so the field is drawn once and settles; after Skip it is a page of its own that slides in.

### D178. Something changed shows the speech model row

Where: `Sources/Awaaz/Onboarding/OnboardingFlow.swift` (OnboardingFlow.showsSpeechRow)

The speech model row: always on the permissions step of the full flow, and in Something changed while Apple's recognizer hears the language and its model is missing, kept once shown, since nothing else leads to it.

### D179. Landing falls back to the take's text

Where: `Sources/Awaaz/Onboarding/OnboardingFlow.swift` (OnboardingFlow.land)

The first take landed: to the done step with the field's text, or the take's own text when the paste has not reached the field.

### D180. New first history row is the landed take

Where: `Sources/Awaaz/Onboarding/OnboardingFlow.swift` (OnboardingFlow.isNewTake)

Whether history's newest take is one made since the try-it step appeared: history reloads after every stored take, so a new first row is the landed take.

### D181. Field text signals landing without a store

Where: `Sources/Awaaz/Onboarding/OnboardingFlow.swift` (OnboardingFlow.isFirstText)

Whether the field went from empty to holding words: the landing signal when the store is closed and history never gains a row.

### D182. Key flip animates words and link separately

Where: `Sources/Awaaz/Onboarding/OnboardingHeading.swift` (OnboardingHeading.body)

The key flip: the words crossfade on fade, while the link, which sits after the line and moves as its width changes, moves on stepChange. Each fade wraps only the words, so the link's frame stays with the line's spring.

### D183. Key cap replace effect off under Reduce motion

Where: `Sources/Awaaz/Onboarding/OnboardingKeyCap.swift` (OnboardingKeyCap.body)

The replace effect scales; Reduce motion keeps the fade alone.

### D184. Onboarding model wires the pure flow

Where: `Sources/Awaaz/Onboarding/OnboardingModel.swift` (OnboardingModel)

The first launch window's state: the step, the grants (read through `PermissionsModel`), the chosen key, the try-it text and whether the first take has landed. The rules live in `OnboardingFlow`; this wires them to the app.

### D185. English model download starts at welcome

Where: `Sources/Awaaz/Onboarding/OnboardingModel.swift` (OnboardingModel.begin)

From the welcome step, so the model downloads while the person grants permissions.

### D186. Speech download only where its row shows

Where: `Sources/Awaaz/Onboarding/OnboardingModel.swift` (OnboardingModel.speechDownloadsStarted, OnboardingModel.startSpeechDownload), `Sources/Awaaz/Permissions/PermissionsModel.swift` (PermissionsModel.speechFailures)

Starts the download for the chosen language once, in the background; it carries on through the later steps. Another language chosen in Settings while the window is open starts its own. Which downloads started and which failed are both kept by language: kept as one, a failed language left and chosen again said Downloading for good, with no button. A sample opening only shows the row, and Something changed downloads only a model whose row it shows, so a failure never shows without the row.

### D187. Step transition reads travel live from model

Where: `Sources/Awaaz/Onboarding/OnboardingStepTransition.swift` (OnboardingStepTransition)

A page arriving and leaving: the incoming page slides in 16 pt from the side it travels from as it fades in, the outgoing one slides 16 pt the other way as it fades out. Under Reduce motion every change crossfades in place. The landing keeps its page and runs no transition; OnboardingTakeStep changes it in place. It reads the travel from the model as the transition runs rather than holding a copy: a removed step keeps the transition it was last drawn with, which knows only the change that brought it in, not the one taking it away.

### D188. Onboarding step transition direction from phase sign

Where: `Sources/Awaaz/Onboarding/OnboardingStepTransition.swift` (OnboardingStepTransition.body)

willAppear is -1 and didDisappear 1: in from the travel side, out against it.

### D189. Try-it and done steps share one page

Where: `Sources/Awaaz/Onboarding/OnboardingTakeStep.swift` (OnboardingTakeStep)

Steps 4 and 5 on one page. Try it: a real field, focused on arrival so the focus guard sees an editable field in the frontmost app; the step completes itself when the first take lands, as history gains a row or, with the store closed, the field gains words. Done: the sentence that landed, where the app lives now, and the way to Takes. The landing changes the page in place: the headings crossfade, the one field keeps its place and settles from the try-it height to the sentence's, drawn over the menu bar strip so it uncovers it, and the strip fades in where it rests. The field only ever holds the done step's room, drawing taller on the try-it step, so nothing under it moves. After Skip the done step is a page of its own, without the field.

### D190. Onboarding field sits over the strip

Where: `Sources/Awaaz/Onboarding/OnboardingTakeStep.swift` (OnboardingTakeStep field zIndex)

Over the strip, which it uncovers as it settles from the try-it height.

### D191. Try-it field sized by hidden sentence

Where: `Sources/Awaaz/Onboarding/OnboardingTakeStep.swift` (OnboardingTakeStep.field)

The one field: the sentence sets its room, hidden under the editor on the try-it step, and the field draws at the try-it height until the landing settles it.

### D192. Step slide direction values

Where: `Sources/Awaaz/Onboarding/OnboardingTravel.swift` (OnboardingTravel.slide)

The side the incoming step slides in from, which the outgoing one leaves away from: 1 for the trailing side, -1 for the leading side, 0 for a crossfade in place. The landing never slides, and neither does anything under Reduce motion.

### D193. Onboarding chrome sits in its own layer

Where: `Sources/Awaaz/Onboarding/OnboardingView.swift` (OnboardingView)

The first launch window's content: the progress line, the step, and the buttons at the bottom trailing corner, Back beside the primary one. The step slides and fades as it changes while the progress line and the buttons stay where they are, so they sit in a layer of their own over it. Each step lays itself out around a hidden copy of its own chrome, so the outgoing and incoming steps overlap at their resting frames and nothing reflows as the chrome comes and goes.

### D194. Back has no Escape shortcut

Where: `Sources/Awaaz/Onboarding/OnboardingView.swift` (OnboardingView.footer)

No Escape shortcut: Escape cancels a take, which the try-it step invites.

### D196. A confirmation keeps its question while leaving

Where: `Sources/Awaaz/Components/AwaazSheet.swift` (View.awaazConfirmation(item:confirmation:confirm:))

A confirmation about one thing or a count (the profile to delete, the Keep takes question, the selected takes to delete, the learned words to remove) is presented from that optional value, fixed when it is asked, with `sheet(item:)`, which keeps the last value's content while the sheet leaves. Its text does not change on the way out or when the selection behind it changes, so it never reads "Delete 0 takes?", and the takes it names are the ones deleted.

### D202. Dictionary header is its own view

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryHeader.swift` (DictionaryHeader)

The Dictionary page's header, a view of its own so the search, the filter and the sort redraw without the lists under them: the title over the word count, then the filter, the sort, the search and Add a word, arranged by `DictionaryHeaderLayout`. The filter narrows the Replacements rows and is off on Snippets and Never learn; the sort offers what the tab in front can sort by, and the one picked is remembered in `defaults`.

### D203. Dictionary header uses one Layout

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryHeaderLayout.swift` (DictionaryHeaderLayout)

The Dictionary header's row, over four views in this order: the title with the line under it, the filter and the sort, the search, and Add a word. With room, one row, the title leading and the rest trailing, bottoms aligned, the search at its full width; with less, the search at its narrow width; with less still, the title over a second row of the menus, the search filling the middle, and Add a word. Only the search is ever squeezed. One `Layout` rather than a `ViewThatFits`, as the Takes header is, since the list scrolls past it.

### D204. Dictionary rows sit in a lazy stack

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryList.swift` (DictionaryList), `Sources/Awaaz/Pages/Dictionary/DictionaryPage.swift` (DictionaryPage.body), `Sources/Awaaz/Pages/Dictionary/VocabularyModel.swift` (VocabularyModel.scrollRequest), `Sources/Awaaz/Pages/Dictionary/NeverLearnTable.swift` (NeverLearnTable.Line)

One of the Dictionary's lists in its card, the mock's .drow rows: column heads in small capitals, then each pair, the heard side struck in amber (or Any spelling), the arrow, the written side in blue, and a quiet line at the end, such as where the row came from. A click selects a row and a double click edits it; the arrow keys move the selection, Return edits and Delete removes while the list has focus. The selected or hovered row shows its Edit and Remove buttons; VoiceOver reads each row as one element with the same two actions. The rows sit in a lazy stack, each a `DictionaryListRow`, so a long list builds only the rows in view. A lazy stack does not follow a selection it knows nothing about, so an arrow key also asks the page to scroll the row it reached into view, moving no more than that needs. Every list's rows have a plain String for an id, and the page passes it on as one: `ScrollViewProxy.scrollTo` given the same id as an AnyHashable finds no row and does nothing, without an error. Return and Delete never act on a row out of sight.

### D205. Dictionary rows draw their own hairline

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryList.swift` (DictionaryList)

Each row draws the hairline over it, so the stack holds nothing but rows.

### D206. Dictionary list is its own accessibility container

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryList.swift` (DictionaryList.body)

A container of its own, so each row keeps its identifier under the list's.

### D207. Dictionary row is Equatable on what it shows

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryListRow.swift` (DictionaryListRow)

One row of a Dictionary list under its hairline: the pair, the quiet line at its end, and its Edit and Remove buttons while it is selected or hovered. A view of its own, equal while what it shows is, so a hover, a selection or a search redraws the rows it changes and no others.

### D208. Row buttons built only while shown

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryListRow.swift` (DictionaryListRow.body)

Built only while they show: two buttons a row, each with its help, were most of what a row cost to scroll in.

### D209. Empty action keeps the dictionary column

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryListRow.swift` (DictionaryListRow)

Keeps the column, so the pair stays under its heads.

### D210. Dictionary page layout and state owner

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryPage.swift` (DictionaryPage)

The Dictionary page of the window: at the top, where this build learns from fixes, the strip saying what learning has learned with an Undo for the newest word, or how a word is learned before then; under it the tabs, each a list in a card. `DictionaryHeader` counts the words and carries the filter, the sort, the search and Add a word, which opens `DictionaryWordSheet`, as editing a row does. All and Learned show Replacements, with the words that only need to be known and the rules learned from fixes; Snippets and Never learn their own. The health line under Replacements counts what else learning has done, beside the clean slate. What the page lists is worked out and kept by `VocabularyModel`, which holds the tab, the search, the filter and the sort.

### D211. Add a word switches to All

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryPage.swift` (DictionaryPage.add)

Opens Add a word, or Add a snippet on Snippets; on Learned it turns to All first, and the filter to All kinds, so the new row stays in view once saved.

### D212. Remove All title chosen by tab width

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryPage.swift` (DictionaryPage.removeAllLearnedButton)

The short title where the full one does not fit beside the tabs, as in a narrow window; VoiceOver and the help read the full one either way. Chosen by the tabs' width rather than a `ViewThatFits`, since the list scrolls past it.

### D213. Dictionary lists derived only on real change

Where: `Sources/Awaaz/Pages/Dictionary/VocabularyModel.swift` (VocabularyModel.replacementRows)

Every Replacements row as stored, A to Z, the search and the filter aside, for the taken heard side check. Kept, with everything below, and worked out again only when the store is read or the tab, the search, the filter or the sort change: the page reads them on every update, and an update that changed none of them leaves its lists alone.

### D214. Store only changed values to avoid redraws

Where: `Sources/Awaaz/Pages/Dictionary/VocabularyModel.swift` (VocabularyModel.keep)

Stores `value` where it differs from what is there, so an equal one redraws nothing.

### D215. Word changes ignore case on kept words

Where: `Sources/Awaaz/Pages/Dictionary/WordChanges.swift` (WordChanges.init(said:written:), WordChanges.CommonRun)

The changes between two token lists, by their longest common run of words. Words match whatever their case, and a kept word reads as written, so a capital the writer added is not counted as a change.

From the front of both lists, a match is always taken; otherwise the heard word is dropped when that leaves a common run as long as skipping the written word would, so a swap lists the dropped words before the written ones. Several shortest lists of changes often exist, and this rule picks which one is shown. It needs one yes or no for each heard word and written word, so the table holds one bit for each and is filled 64 heard words at a time, by a whole-word add and its carry (Hyyro's bit-parallel common subsequence). The work depends on the two lengths only, never on how much the texts differ, which a search by the number of changes (Myers) would. Each word is lowercased once and compared as a number. Until 2026-12-27 the table held the run's length as an integer for each pair, and lowercased both words for each, on every redraw of an open take. `WordChangesTests` keeps that version and compares the two.

### D216. Closing punctuation is its own token

Where: `Sources/Awaaz/Pages/Dictionary/WordChanges.swift` (WordChanges.tokens)

Splits text into words at whitespace and splits off the punctuation that closes a word, so a period or question mark the writer added reads as its own change.

### D217. Privacy page warns when pill is capturable

Where: `Sources/Awaaz/Pages/PrivacyPage.swift` (PrivacyPage.screenDetail)

The screen fact, with a note while a capture flag or the menu's Show Pill in Screenshots lets recordings see the live preview.

### D218. Keep takes segments sit under the title

Where: `Sources/Awaaz/Pages/Settings/SettingsHistorySection.swift` (SettingsHistorySection.body)

The five segments sit under the row's title, where its line keeps one line.

### D219. Microphone ranking is a List inside the card

Where: `Sources/Awaaz/Pages/Settings/SettingsMicrophoneSection.swift` (SettingsMicrophoneSection.body), `Sources/Awaaz/Pages/Settings/MicrophoneList.swift` (MicrophoneList.unknownName, MicrophoneList.rankedNames), `Sources/Awaaz/App/AppState.swift` (AppState.watchMicrophoneNames), `Sources/AwaazCore/Settings.swift` (Settings.microphoneNames)

A List inside the card, for drag to reorder and the arrow keys; its own background and separators give way to the card's. A ranked microphone keeps its place while it is unplugged, and Core Audio names only what is connected, so each one's last name is stored beside the ranking. The app keeps the names at launch and whenever a device comes or goes, and the tab when the ranking changes, so a microphone has its name whether or not the tab was ever open. One ranked and unplugged before names were stored reads Unknown microphone until it is next connected, never its identifier.

### D220. Locale picker always includes the chosen one

Where: `Sources/Awaaz/Pages/Settings/SettingsModelsSection.swift` (SettingsModelsSection.choices)

The supported locales, plus the chosen one so the picker never shows an empty selection.

### D221. Settings tabs stay out of the key loop

Where: `Sources/Awaaz/Pages/Settings/SettingsPage.swift` (SettingsTabBar)

Out of the key loop, so Tab moves through the cards' controls; Command 1 to 6 and VoiceOver reach them.

### D222. Granted check animates only after a pending state

Where: `Sources/Awaaz/Permissions/PermissionRow.swift` (GrantedMotion)

The Granted check's motion, shared by the permission rows and the Globe key status in Settings: the check arrives on permissionGranted, but only once the row has shown what came before it, so a check already in place as the window appears does not animate in.

### D223. Only rows that showed pending animate the check

Where: `Sources/Awaaz/Permissions/PermissionRowState.swift` (PermissionRowState.isPending)

Whether the row shows something short of the check that the person can see: a button, the download, or a reason. Only a row that has shown one of these animates its check in; a row whose first known state is the check, read as the window appears, just shows it.

### D224. Mini pill restores its accessibility action

Where: `Sources/Awaaz/Preview/MiniPill.swift` (MiniPill.body)

The children are ignored for one label, which drops the button's press; put it back.

### D225. Take in flight wins over Paused

Where: `Sources/Awaaz/Preview/MiniPillStatus.swift` (MiniPillStatus)

What the mini pill at the bottom of the sidebar says: the same states the pill shows while you speak, plus Paused and the permissions nudge. A take in flight wins over Paused, since pausing only stops the next press.

### D226. Caption row laid out at card width

Where: `Sources/Awaaz/Preview/PreviewCaptionRow.swift` (PreviewCaptionRow)

`[indicator][6 pt][caption][spacer][hint or Done]`, 32 pt tall with its content centred. Laid out at the card's width even in the pill, where the panel clips everything right of the caption; a carried take's row ends at the pill's edge instead. The caption, indicator, hint and Done swap with Brand.Motion.rowSwap, the old one gone before the new one reads.

### D227. Preview demo states review panel without mic

Where: `Sources/Awaaz/Preview/PreviewDemo.swift` (PreviewDemo)

Sample states for reviewing the panel without a microphone: the debug menu item cycles through them and `--preview-demo <state>` shows one at launch. `take` plays a whole take instead.

### D228. Demo take only arms the model

Where: `Sources/Awaaz/Preview/PreviewDemo.swift` (PreviewDemo.apply(to:))

Puts the model into this state; the panel follows. `take` only arms it, since the whole take runs on a clock in `PreviewDemoTake`.

### D229. Demo take timings are in seconds

Where: `Sources/Awaaz/Preview/PreviewDemoTake.swift` (PreviewDemoTake.firstWord)

Seconds from hotkey down to the first word, and between words.

### D230. Demo writer timings are in seconds

Where: `Sources/Awaaz/Preview/PreviewDemoTake.swift` (PreviewDemoTake.writerStart)

Seconds from release to the writer starting, from the writer starting to its first token, and from its first token to the insert.

### D231. Dispatch target asked for after placement

Where: `Sources/Awaaz/Preview/PreviewDemoTake.swift` (PreviewDemoTake.target)

Where the dispatch goes, asked for once the panel is placed.

### D232. Demo take RMS is sampled in seconds

Where: `Sources/Awaaz/Preview/PreviewDemoTake.swift` (PreviewDemoTake rms(at:))

The RMS at `time` seconds into the take.

### D233. Carry countdown ring round a copied sheet

Where: `Sources/Awaaz/Preview/PreviewIndicatorView.swift` (CarryCountdown)

A ring that starts full at 12 o'clock and empties back toward it over the carry, round a small solid sheet that keeps it reading as copied. Under Reduce Motion it steps once a second instead of gliding.

### D234. Lock badge is never a control

Where: `Sources/Awaaz/Preview/PreviewLockBadge.swift` (PreviewLockBadge)

The lock of a locked take: a listening disc with the lock in onAccent, ringed in the panel's surface so it reads as its own object sitting on the panel's corner. Never a control: the panel takes no clicks, so it always shows the lock and never a close mark.

### D235. Preview model is the panel's one state

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel)

State the preview panel renders. The coordinator writes it, `PreviewView` reads it and `PreviewPanel` shows, hides and dispatches the window from it.

### D236. Leaving panel keeps its last phase

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.shownPhase)

What the panel draws: the last phase that was not idle, so a leaving panel keeps its caption and indicator instead of blanking them on the way out.

### D237. Dispatch progress runs from 0 to 1

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.dispatch)

How far the dispatch has gone, 0 to 1, with the card's and the words' opacity (D391); the view scales toward the target on it.

### D238. Dispatch target uses AppKit screen coordinates

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.dispatchTarget)

Where the text went, in AppKit screen coordinates, when the focused field reported it.

### D239. Notice button frame reported for hit testing

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.noticeActionFrame)

Where the notice's button is, in the panel's content coordinates with the origin at the top left; the view reports it so the panel can take a click on it before the drag does.

### D240. Done frame is observed

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.carryDoneFrame)

Where Done is, in the panel's content coordinates with the origin at the top left, as for the notice's button. Observed: the panel works out again whether the card stands aside when Done moves under a pointer that did not.

### D241. Carried card stands aside for the box

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.standsAside)

Whether the card stands aside for the box under it: a take is carried and the pointer is on the card but not on Done, so the card fades and lets clicks through.

### D242. Panel speaks through announcements

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.announce)

Says a state change to VoiceOver; the panel never takes focus. Tests listen in.

### D244. Notice tap returns whether it handled it

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.tapNotice(at:))

Runs the notice's button when `point`, in the panel's content coordinates, is on it and a notice with a button is up; returns whether it did, so the panel drags otherwise.

### D245. standsAside needs one coordinate space

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.standsAside)

Whether the card stands aside with the pointer at `pointer`: on the card, off Done. All in one coordinate space.

### D246. Trace heights are 0 to 1 of the slot

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.push(_:))

Adds level buckets as trace heights, 0 to 1 of the slot.

### D247. Held outcome set again restarts its hold

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.phaseChanged)

A held outcome set again, a second Copied, starts its hold over and is said again.

### D248. Carry ring restarts after a miss

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.phaseChanged)

The ring starts full when the carry starts, and again after a miss, since the carrier's clock starts again then too.

### D249. Early release is an accidental tap

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.phaseChanged)

A release before the pill appeared was an accidental tap: it stays hidden.

### D250. Armed delay hides accidental taps

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.scheduleShow)

Shows the panel after the armed delay, so an accidental tap never shows it.

### D251. Panel announces state changes to VoiceOver

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.postAnnouncement(_:))

The panel never takes focus, so VoiceOver hears state changes as announcements.

### D252. Notice is a value FixLearning owns

Where: `Sources/Awaaz/Preview/PreviewNotice.swift` (PreviewNotice)

What the pill says when learning from fixes has something to tell: the words it added, what an undo of them did, or a rule whose output the person corrected. A value the pill draws; `FixLearning` makes it and handles its one button.

### D253. VoiceOver notices with a button stay 10s

Where: `Sources/Awaaz/Preview/PreviewNotice.swift` (PreviewNotice.voiceOverHold)

The shortest a notice with a button stays while VoiceOver runs, so it can be heard out and answered.

### D254. Notice button is drawn, hit-tested by panel

Where: `Sources/Awaaz/Preview/PreviewNoticeView.swift` (PreviewNoticeView)

The notice, drawn in the pill's place with the card's anatomy: the change on top, the caption row under it, and the one-time lines below on the first notice ever. It takes the card's width, with the keys and button pushed to the trailing edge. The button is drawn, not a control: the panel never becomes key, so it hit-tests the frame reported here and runs the action itself (`PreviewPanel.sendEvent`), which takes the first click without taking focus.

### D255. Panel window sized once for the largest card

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel)

The floating, non-activating window that hosts `PreviewView` above every space. It is sized once for the largest card, so SwiftUI grows the pill into the card inside it without the window resizing; it appears after the armed delay, and it leaves either along the path it came or, after an insert, by travelling to the insertion point while the card shrinks and fades.

### D256. Only drag moves are remembered as placement

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.drag)

The drag in progress: where the pointer and the window were when the button went down. Every move while it is set is the person's and is remembered; any other move of the window is not.

### D257. Panel capturable only in Awaaz Dev

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.capturableForRecording)

Whether every panel is capturable, as the launch demo's is: in Awaaz Dev, so the pill can be screenshotted the pill and its notices while they are designed; never in Awaaz, since the notice of a learned word can name a client. The Privacy page's Screen row reads it too.

### D258. allowCapture lets a person record a bug

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.allowCapture)

Lets screenshots and recordings see the panel while `on`, for a bug the person wants to capture; off, it goes back to what it was made with.

### D259. Preview panel hidden from screenshots by default

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.init)

`capturable` lets screenshots and recordings see the panel, for the design checks the launch demo exists for; in the product the live transcript and the notices stay out of them, unless `capturableForRecording` is on.

### D260. Panel moves itself, not by window drag

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.init)

The panel moves itself (`sendEvent`): a window server drag tiles the window to half the screen when Option is held, and Option is Awaaz Dev's dictation key.

### D261. Live transcript excluded from screen capture

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.init)

The live transcript stays out of screenshots, screen recordings and screen sharing, except when the launch demo shows the panel for a screenshot or the temporary recording flag is on.

### D262. Plain container view between window and host

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.init)

A plain container between the window and the hosting view: as the content view itself, the hosting view would resize the window to its ideal size from the top-left corner.

### D263. Panel takes clicks itself and drags manually

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.sendEvent)

Any click on the card drags it, in every state, except one on the notice's button, which runs at once: the panel never becomes key, so the click is taken here, the first one, and the app the person is typing in keeps focus. Moving by the window background alone left the drag to the window server's idea of the SwiftUI content, which missed most clicks on the pill. The panel follows the pointer itself rather than through `performDrag`: the window server's drag tiles a window held with Option to half the screen, showing a grey half-screen preview and then snapping the card there (2026-10-05).

### D264. Flip click point for SwiftUI frames

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel mouse down)

SwiftUI reports the button's frame from the top left of the content.

### D265. Dispatch is exempt from edge clamping

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.constrainFrameRect)

Keeps the card area inside the visible frame by the edge margin, during drags included. A dispatch may travel anywhere, even off the edge, so it is left alone.

### D266. Only a drag updates the remembered place

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.windowDidMove)

Remembers where a drag left the card. Only a drag counts: AppKit also posts moves when it orders the window in, and a dispatch moves it on purpose.

### D267. Re-arm observation before syncing

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.observe)

Re-arms observation of the model's visibility after every change. It re-arms before syncing so a change made while syncing is not missed.

### D268. A new take takes over a leaving panel

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.present)

A take that starts while the panel is leaving takes it over: a dispatch is abandoned and the card comes back from nothing at home; a hide is retargeted by the show spring.

### D269. Hide completion keeps a retargeted panel

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel hide completion)

A take that started during the hide keeps the panel; the show retargeted it.

### D270. Carried card stands aside under the pointer

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.followPointerWhileCarrying)

While a take is carried the card sits where chat boxes do, at the bottom centre, and a click on it only dragged it: the box under it could not be clicked (2026-11-11). So while a take is carried, the pointer on the card, off Done, fades the card and lets clicks through to the box under it. The pointer is followed by its move events, from other apps and from this one, only while a take is carried. It is worked out again on every sync while on, after the card is presented and as the card or Done move, so a pointer that does not move still gets the right answer.

### D271. Done frame maps to borderless window

Where: `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel stand aside)

Done's frame is reported from the top left of the content; the window is borderless, so the content is the whole window.

### D272. Landed hold long enough to read

Where: `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.hold)

Long enough to read where it went.

### D273. Carrying hold outlasts the carry by 1s

Where: `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.hold)

The carry ends the state itself; the hold only outlasts it in case it never does.

### D274. Screens keyed by display id

Where: `Sources/Awaaz/Preview/PreviewPlacement.swift` (PreviewPlacement.identifier)

The display id is stable for the same monitor across launches; the name is the fallback.

### D275. Growth animations sit above the centring

Where: `Sources/Awaaz/Preview/PreviewRoot.swift` (PreviewRoot)

The panel's root view: the card at the bottom centre of a window sized for the largest card, with room for the shadow around it, so the window never resizes while the card grows. The growth animations sit here, above the centring, so the card grows from its centre and its bottom edge instead of jumping to its final place and growing from a corner.

### D276. One word list drives text and animation

Where: `Sources/Awaaz/Preview/PreviewText.swift` (PreviewText)

The words in the preview panel and when each one's color or opacity began to change, so the view draws textFirm and textSettle from a clock. One list of words, one attributed text, so wrapping never depends on the animation.

### D277. Words keep leading whitespace to rejoin text

Where: `Sources/Awaaz/Preview/PreviewText.swift` (PreviewText.Word)

One word with the whitespace before it, so joining the words restores the text.

### D278. A word changing in place keeps its fade

Where: `Sources/Awaaz/Preview/PreviewText.swift` (PreviewText.show)

Shows the recogniser's text. Words that stay keep their state; a word that moves from volatile to committed firms, one after another from the left. Words past the end fade in, one after another from the left; a word that changes in place, as a volatile tail grows, keeps its fade rather than starting it again.

### D279. Writer text moves only once it diverges

Where: `Sources/Awaaz/Preview/PreviewText.swift` (PreviewText.write)

Shows the writer's text so far. While it only repeats the transcript nothing moves; from the first word that differs, the transcript leaves word by word and the written words arrive word by word as they land. `isFinal` marks the whole text, so a last word that is only a prefix of the transcript's, or a transcript longer than the text, counts as different.

### D280. A partial last token may be a prefix

Where: `Sources/Awaaz/Preview/PreviewText.swift` (PreviewText.divergence)

The index of the first word of `target` that is not the transcript's word at the same place, or nil while the target only repeats the transcript. Unless final, the target's last word may be a prefix of the transcript's, since a token can end mid-word.

### D281. Preview text is its last lines, drawn per word

Where: `Sources/Awaaz/Preview/PreviewTextBlock.swift` (PreviewTextBlock)

The live words, wrapped plainly at the card's width and drawn word by word by `PreviewWordRenderer` from the display clock. Past five lines the block keeps its bottom in view and the oldest lines scroll out of the top. Only the last lines are given to SwiftUI (D425), and a new text is composed once, not once a frame (D428).

### D282. Preview text uses 20 pt leading

Where: `Sources/Awaaz/Preview/PreviewDrawnWords.swift` (PreviewDrawnWords.lineSpacing)

The extra spacing that lifts the system line height to the 20 pt leading.

### D283. Pill and card are one rounded rect

Where: `Sources/Awaaz/Preview/PreviewView.swift` (PreviewView)

The pill, then the card: one continuous rounded rectangle of radius 16 at two sizes, so growth is width and height only and never passes through a circle. The content is laid out at the card's width from the first frame and the panel clips it while it grows, so nothing reflows. Appears with a fade, a scale from 0.96 and a blur, anchored at the bottom; leaves by dispatch toward where the words went. The panel turns every click into a drag of the card (`PreviewPanel.sendEvent`), so a button added here would never fire; the notice's one button and a carried take's Done are hit-tested by the panel before the drag.

### D284. Solid surface, not Liquid Glass

Where: `Sources/Awaaz/Preview/PreviewView.swift` (PreviewView.surfaced)

A solid surfaceElevated, not glass: Liquid Glass sets its luminance from what is behind it, so over a white page the dark pill turned mid-grey with white text on it, whatever the tint, and the window behind bled through its edge. The keylines and shadows carry the shape where the surface and the background share a tone.

### D285. Carried row spans panel so Done shows

Where: `Sources/Awaaz/Preview/PreviewView.swift` (PreviewView)

A carried take's row ends at the panel's edge, so Done shows in the pill too.

### D286. Done is drawn, run by the panel

Where: `Sources/Awaaz/Preview/PreviewView.swift` (CarryActions)

Done at the end of a carried take's caption row, with esc inside it. Drawn, not a control, as the notice's button is: it reports its frame and the panel runs it (`PreviewPanel.sendEvent`).

### D287. Word index attribute for per word styling

Where: `Sources/Awaaz/Preview/PreviewWordIndex.swift` (PreviewWordIndex)

Marks each word's run in the preview text with its index, so the renderer can give every word its own opacity and color in one text.

### D288. Words tinted by color multiply over white

Where: `Sources/Awaaz/Preview/PreviewWordRenderer.swift` (PreviewWordRenderer)

Draws the preview text word by word: each word's color between volatileText and textPrimary (textFirm) and its opacity as it arrives live (textArrive) or leaves and arrives in a settle (textSettle), read from `now`. The text is laid out in white and each word is tinted with a color multiply, so wrapping never changes.

### D289. Carry ring uses system accent color

Where: `Sources/Awaaz/Take/CarryOutline.swift` (CarryRing)

The ring itself, in the system accent so it reads as a target in any app.

### D290. Trace scrolls from a clock, drains after release

Where: `Sources/Awaaz/Take/LevelHistory.swift` (LevelHistory)

The trace's data: the last 40 buckets of this take as point heights, how many buckets the take has produced, and the moments the trace needs to scroll and spring from a clock rather than a timer. After release no more buckets arrive; silence scrolls in at the same pace instead, so the shape drains into the caret.

### D291. Trace point distance in points, height fraction

Where: `Sources/Awaaz/Take/LevelHistory.swift` (LevelHistory.Point)

One point: how far left of the slot's right edge it sits, in points (fractional while it scrolls), and its height as a fraction of the slot.

### D292. Bucket scroll speed is 0.08 s per point

Where: `Sources/Awaaz/Take/LevelHistory.swift` (LevelHistory.bucketSeconds)

Seconds one bucket takes to scroll one point.

### D293. New buckets continue from what is shown

Where: `Sources/Awaaz/Take/LevelHistory.swift` (LevelHistory.push)

Adds buckets that just arrived. The scroll picks up from where it is on screen and the newest point springs from the height it shows now, so bursts never jump.

### D294. Level line draws only produced buckets live

Where: `Sources/Awaaz/Take/LevelHistory.swift` (LevelHistory.points)

Live, only produced buckets are drawn; after release silence follows them in.

### D295. Resting point and one-bucket overhang

Where: `Sources/Awaaz/Take/LevelHistory.swift` (LevelHistory.points)

Index -1 is the resting point the line starts from, so an empty take is a dot. A point up to one bucket right of the edge is kept so the line reaches the edge as it scrolls.

### D296. No caption when Paste again landed

Where: `Sources/Awaaz/Take/PasteAgainOutcome.swift` (PasteAgainOutcome.caption)

The line under the take's Paste again for a moment after it ran, or nil when the paste landed and the marker going says so.

### D297. Bursts drawn oldest first

Where: `Sources/Awaaz/Today/TodayDayTrace.swift` (TodayDayTrace.trace)

Oldest first, so a newer burst draws over an older one it overlaps.

### D298. Today page colors: amber said, blue written

Where: `Sources/Awaaz/Today/TodayPage.swift` (TodayPage)

The window's home page: the day in one sentence ending in a caret, the day as one trace with every take its own burst, a line of plain numbers, the day's takes beside the words learned today, and a quiet week. Amber is what was said, blue what awaaz wrote. Reads the history and the dictionary from `AppState` in the environment. Opening a take or the Dictionary calls `openTake` and `openDictionary`; left out, they move `AppState.page` and select the take in the Takes list.

### D299. Today page refreshes once a minute

Where: `Sources/Awaaz/Today/TodayPage.swift` (TodayPage.body)

Once a minute, so the now caret moves and the page rolls over at midnight.

### D300. Today takes list is lazy

Where: `Sources/Awaaz/Today/TodayPage.swift` (TodayPage.takes)

Every take of the day, newest first; lazy, so a long day builds only the rows in view.

### D301. Opening a take clears Takes filters

Where: `Sources/Awaaz/Today/TodayPage.swift` (TodayPage.open)

Shows a take on the Takes page, every filter off so it is in the list.

### D302. Today counts come from stats, not the list

Where: `Sources/Awaaz/Today/TodaySummary.swift` (TodaySummary)

What the Today page says about the day, worked out from the listed takes, what fixes to them did, the dictionary's records and the store's stats for the day and the week: the sentence, the numbers line, the words learned, the span of the day trace and the week's facts. Pure, so every line of copy is tested. The history lists only its newest takes, so the day's counts and the week come from the stats when they cover `now`, and from the listed takes otherwise; the trace, the list and the top app always use the listed takes, which hold the most recent.

### D303. Headline split so spoken part is colored

Where: `Sources/Awaaz/Today/TodaySummary.swift` (TodaySummary.Headline)

The heading's sentence in three parts, so the spoken part can be drawn in the voice color: `Today you said ` then `164 words` then `, most of them to T3 Code`.

### D304. Top app share runs from 0 to 1

Where: `Sources/Awaaz/Today/TodaySummary.swift` (TodaySummary.topAppShare)

The share of today's words that went to `topApp`, 0 to 1.

### D305. Trace last hour counted past midnight

Where: `Sources/Awaaz/Today/TodaySummary.swift` (TodaySpan.lastHour)

The trace's usual end, 1 AM the next morning, in hours after midnight.

### D306. Today row hover actions show at once

Where: `Sources/Awaaz/Today/TodayTakeRow.swift` (TodayTakeRow)

One of the day's takes on the Today page: its time in mono, its fingerprint, the text clamped to two lines, and under it the app, the length, whether a fix taught a word, and for a take that did not land the marker and Paste again. Hovering shows Copy and Open in Takes at the top trailing corner, at once, since the pointer crosses rows all day.

### D307. Paste again caption sits under the line

Where: `Sources/Awaaz/Today/TodayTakeRow.swift` (TodayTakeRow)

Paste again's caption under the line, where a long one can wrap.

### D308. Copy feedback fades, so Reduce Motion keeps it

Where: `Sources/Awaaz/Today/TodayTakeRow.swift` (TodayTakeRow.copy)

Copies, and Copy reads as done for a moment: the symbol replace is a fade, so it plays under Reduce Motion too.

### D309. Preview trace and fingerprints share one path

Where: `Sources/Awaaz/Trace/TracePath.swift` (TracePath)

The drawing the preview's trace and the history's fingerprints share: a polyline through level points, one per bucket, where a point's height is its fraction of the slot.

### D310. Trace newest point inset half a stroke

Where: `Sources/Awaaz/Trace/TracePath.swift` (TracePath.trace)

The line through `points` in a slot `size` tall, each point `spacing` apart, the newest at the right edge less half the stroke so its round cap ends on the edge. A single point is drawn as a short stub so the round caps make a dot.

### D311. Fingerprint resamples by mean, not max

Where: `Sources/Awaaz/Trace/TracePath.swift` (TracePath.resample)

Heights as fractions of the slot, `count` of them, each the mean of the levels it covers, so pauses between phrases survive; silence when there are no levels.

### D312. Trace y keeps the stroke inside the slot

Where: `Sources/Awaaz/Trace/TracePath.swift` (TracePath.y)

A height fraction as a y coordinate: silence sits one point above the bottom of the slot, the loudest one point below its top, so the 1.5 pt stroke stays inside.

### D313. Trace shows last 3.2 s of level

Where: `Sources/Awaaz/Trace/TraceView.swift` (TraceView)

The trace and the caret: the take's last 3.2 s of level as one 1.5 pt line, newest at the right beside the caret, scrolling and springing while `isRunning`, moved by Core Animation (D442). The caret blinks from a clock of its own, which runs only while the take is being written.

### D314. App icon falls back when unbundled

Where: `Sources/Awaaz/Window/AppIcon.swift` (AppIcon)

The app icon for the first launch window: AppIcon.icns from the bundle, or the mark on its charcoal plate when the build runs unbundled and macOS would show the generic icon instead.

### D315. Fallback icon follows macOS icon grid

Where: `Sources/Awaaz/Window/AppIcon.swift` (AppIcon.fallback)

The icon's geometry: the plate is 824 of 1024 wide, the mark 58 percent of the plate, in listening amber on a warm charcoal gradient.

### D316. App icons cached once per bundle id

Where: `Sources/Awaaz/Window/AppIconLookup.swift` (AppIconLookup)

The icon Finder shows for an installed app, looked up by bundle id once per id: the take detail redraws on every playback tick.

### D317. List selection highlight off, one probe per list

Where: `Sources/Awaaz/Window/ListSelectionHighlightOff.swift` (ListSelectionHighlightOff)

Turns off the table's own selection highlight for a List, so its rows draw their selection themselves, in the brand's colors and shapes. Put behind a row, it finds the table above it; put behind the List itself, it finds the table lying over it, which costs a long list one view instead of one a row (measured 2026-10-07 on Takes: a tenth of scrolling and a fifth of opening the page).

### D318. Covered table search runs until found

Where: `Sources/Awaaz/Window/ListTableProbe.swift` (ListTableProbe.find)

Behind a List: no table above, so the one lying over this view, looked for until it is found and again only if it leaves the window.

### D319. Main window is a plain stack, not NavigationSplitView

Where: `Sources/Awaaz/Window/MainWindow.swift` (MainWindow)

The one window: the sidebar on the window's paper and the page in front a step lighter, a hairline between them, with no inset card. A plain stack rather than a NavigationSplitView, whose sidebar is a floating card that cannot be flattened; the sidebar's lists keep the arrow keys and VoiceOver, and the window keeps its toolbar for the traffic lights; the search of Takes and of the Dictionary sits in the page's header. Every page opens with its own `PageHeader` and sets its `navigationTitle`, which titles the window in the Window menu and Mission Control but is not drawn: the toolbar shows no title and no background of its own, so the paper runs up under it.

### D320. Detail is clipped in a narrow window

Where: `Sources/Awaaz/Window/MainWindow.swift` (MainWindow.body)

A page wider than the window is clipped rather than pushing the sidebar out of the window.

### D321. Toolbar kept empty on every page

Where: `Sources/Awaaz/Window/MainWindow.swift` (MainWindow.body)

Keeps the toolbar, and so every page's top, the same on every page; no page puts a control in it.

### D322. Deleted takes undoable until window closes

Where: `Sources/Awaaz/Window/MainWindow.swift` (MainWindow.body)

Deleted takes and meetings can be put back until the window closes, whichever page is in front.

### D323. Only one sidebar group shows a selection

Where: `Sources/Awaaz/Window/Page.swift` (Page.selection(in:page:))

Which of `rows` is selected while `page` is in front: its row, or none when the page sits in the other group, so only one group ever shows a selection.

### D324. Sidebar is two Lists sharing the page

Where: `Sources/Awaaz/Window/Sidebar.swift` (Sidebar)

The window's sidebar: the wordmark, Today, Takes, Meetings, Dictionary and Apps at the top, Privacy and Settings at the bottom, and the mini pill under them. Two lists share the page as their selection, so arrow keys move through each group and VoiceOver reads them as lists, and each row draws its own wash, the mock's, in place of the system's highlight. Today carries the count of today's takes that did not land; the row is the way in, and Today lists those takes with Paste again on them.

### D325. Sidebar uses List for selection and accessibility

Where: `Sources/Awaaz/Window/Sidebar.swift` (Sidebar.list)

A List for its selection, arrow keys and accessibility, drawn as the mock's rows: no highlight of its own, each row washing itself.

### D326. Awaaz Dev wordmark carries a DEV tag

Where: `Sources/Awaaz/Window/Wordmark.swift` (Wordmark)

The mark and the name at the top of the sidebar: the wave in the voice's amber ending at a caret in the text color, then `awaaz`, tight, as the brand sets the wordmark. Awaaz Dev puts a quiet DEV tag after it, in the slate blue of its icon, so its window never passes for Awaaz's.

### D327. Wordmark wave copies the icon geometry

Where: `Sources/Awaaz/Window/Wordmark.swift` (MarkWave)

The mark's wave: one full period over 0.70 of the width, amplitude 0.16, on the middle line; the icon's geometry on a 100 unit square.

### D328. Mark wave cubics approximate a sine

Where: `Sources/Awaaz/Window/Wordmark.swift` (MarkWave.path)

Quarter-period cubics: steepest at the middle line, flat only at the crests, as a sine.

### D329. Wordmark caret proportions

Where: `Sources/Awaaz/Window/Wordmark.swift` (MarkCaret)

The mark's caret: 0.65 of the width tall, after a gap of 0.16.

### D330. Selecting a take opens it in its row

Where: `Tests/AwaazE2ETests/TakesTests.swift` (select)

Makes the take holding `text` the only selection, as a click does, which opens it in its row, and waits for the open take. In the journal, setting AXSelected on the row works in the background. Setting AXSelectedRows on the outline returns AXError.failure.

### D331. What it heard shows only on differences

Where: `Tests/AwaazE2ETests/TakesTests.swift` (aTakeWrittenAsHeardShowsNoWhatItHeard)

What it heard shows only where the words differ from what was written; this take was written as heard, so the open take has none. The words struck through for a take that differs are `HistoryHeard`'s, covered offscreen.

### D332. Layout checks caught Apps page bugs

Where: `Tests/AwaazE2ETests/VisualTests.swift` (VisualChecks.check)

`layout` for a page. Found by these checks and fixed since: the Apps page's Tone row squeezed a few letters to a line, and its editor running past the window's edge at the minimum width.

### D333. Dynamic colors made only by Brand

Where: `Tests/AwaazTests/ConcurrencyEscapesTests.swift` (ConcurrencyEscapesTests.everyDynamicColorIsMadeInOnePlace)

Every dynamic color is made by `Brand.Color.appearance`, whose provider is nonisolated: a provider written in the app target is main actor and traps when an accessibility query resolves it off the main thread.

### D334. Brand colors resolve on any thread

Where: `Tests/AwaazTests/CrashSafetyTests.swift` (CrashSafetyTests.brandColorsResolveOffTheMainThread)

2026-10-28: an Accessibility query off the main thread made SwiftUI resolve the brand colors there, and the main actor provider trapped. Every dynamic color now resolves on any thread.

### D335. Dictionary rows sorted A to Z

Where: `Tests/AwaazTests/DictionaryListingTests.swift` (replacements)

A to Z, as the model keeps them: two learned rules, a typed one and two words.

### D336. Fix bar fixture pane geometry

Where: `Tests/AwaazTests/FixBarPlacementTests.swift` (bounds)

A pane 400 pt wide showing the text from y 0, the text's lines 22 pt tall.

### D337. Quiet gap counts from take end

Where: `Tests/AwaazTests/HistoryQuietGapTests.swift` (HistoryQuietGapTests)

An hour between the starts, but the earlier take spoke for a minute of it.

### D338. Missed chip stays at zero

Where: `Tests/AwaazTests/MissedTakeTests.swift` (MissedTakeTests)

The chip in force stays, at 0, so the person sees the list emptied.

### D339. Late store listing is not a landing

Where: `Tests/AwaazTests/OnboardingFlowTests.swift` (OnboardingFlowTests)

The store opening late and listing an older take is not a landing.

### D340. Repeated outcome restarts its hold

Where: `Tests/AwaazTests/PreviewModelHoldTests.swift` (PreviewModelHoldTests)

A held outcome set again while it is up starts its hold over and is said again.

### D341. Miss returns to carrying

Where: `Tests/AwaazTests/PreviewModelHoldTests.swift` (PreviewModelHoldTests.aMissGoesBackToCarrying)

A miss says so for a moment and goes back to carrying, not away: the take is still carried, and the ring starts full again with the carrier's clock.

### D342. Caption swap never shows two at once

Where: `Tests/AwaazTests/RowSwapTests.swift` (RowSwapTests)

The caption row's swap must never show two captions legibly at once: a symmetric crossfade drew "Copied." over "Writing" for about 100 ms in a 60 fps recording (2026-11-12).

### D343. Caption legible above 0.3 opacity

Where: `Tests/AwaazTests/RowSwapTests.swift` (legible)

Above this opacity a caption reads as a word.

### D344. Row swaps come from Brand.Motion.rowSwap

Where: `Tests/AwaazTests/RowSwapTests.swift` (RowSwapTests)

Every swap in the caption row and its indicator comes from Brand.Motion.rowSwap, so no file builds its own crossfade that lets old and new overlap.

### D345. Undated rows sort after dated ones

Where: `Tests/AwaazUITests/FeatureTests.swift` (theSortOrdersTheReplacements)

The header's sort orders the rows: newest first by when a row was added, any saved before awaaz kept track, which have no date, after them.

### D346. Filter and sort only where rows allow

Where: `Tests/AwaazUITests/FeatureTests.swift` (theFilterAndTheSortAreOffWhereATabHasNoneToPick)

The filter is the Replacements rows' alone, and a tab offers only the sorts its rows can take: Snippets has neither to pick from.

### D347. Search lives in page header

Where: `Tests/AwaazUITests/FeatureTests.swift` (searchIsOnThePageNotInTheToolbar)

The search is on the page, in the header of Dictionary and of Takes, never in the toolbar.

### D348. Carried take Done lives in caption row

Where: `Tests/AwaazUITests/FeatureTests.swift` (Features.aCarriedTakesDoneIsInTheCaptionRow)

A carried take's Done sits in the caption row in place of the hint, so it fades with the card and arrives with the caption; while listening the row shows the hint.

### D349. Designed ellipses mark asking buttons

Where: `Tests/AwaazUITests/Harness/TextCheck.swift` (designedEllipses)

The titles that end in an ellipsis on purpose: a button that asks something first.

### D350. Return never confirms a deletion

Where: `Tests/AwaazUITests/KeyboardTests.swift` (returnNeverConfirmsADeletion)

Return never deletes: a confirmation's destructive button has no shortcut, and Cancel keeps Escape.

### D351. Command F carried by search glass

Where: `Tests/AwaazUITests/KeyboardTests.swift` (commandFFocusesTheDictionarySearch)

Command F, carried by the search field's glass, puts the focus in the Dictionary's search.

### D352. Lock badge overhangs the card

Where: `Tests/AwaazUITests/LayoutCollisionTests.swift` (rules)

The lock badge rides the card's top right corner by design.

### D353. Takes table highlight off once

Where: `Tests/AwaazUITests/OffscreenUI.swift` (OffscreenUI.theTakesListDrawsNoSelectionHighlightOfItsOwn)

The journal draws its own selection: its table's highlight is off, turned off once from behind the list rather than by every row.

### D354. Long day costs little more to open

Where: `Tests/AwaazUITests/TakesBenchmark.swift` (todayOpens)

Opening Today on a short day and on a long one: the list builds the rows in view only, so the long day should cost little more than its trace's extra bursts.

### D355. Playback redraws per frame only while playing

Where: `Sources/Awaaz/History/HistoryDetailView.swift` (HistoryDetailView.audioBar), `Sources/Awaaz/History/AudioPlayback.swift` (AudioPlayback.elapsed, AudioPlayback.reconcile)

The playhead and the time read the player's position when they are drawn, inside a `TimelineView(.animation(paused:))` that is paused unless a take plays, so nothing reads or wakes while playback is paused, stopped or never started. The end of a take comes from AVAudioPlayer's delegate, which rewinds the playhead to the start. The delegate is not called when the player stops on its own, as when the output device goes away or playback is interrupted, so each tick of the running timeline asks the player whether it still plays and, if not, settles on paused where it stopped, which pauses the timeline too. No timer is added: the check rides the frames that already run while playing. The play state comes from the player after `play()`, so a refused start stays on Play.

### D356. Notice hold pauses while the pointer is on the card

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.isPointerOnCard); `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.trackCard)

A notice waits while the pointer is on the card, so it can be read and its button reached, and runs on for what is left of its hold once the pointer goes. The panel tells the model through a tracking area over the card, active even though the panel is never key, set again as the card changes size, with the pointer read once each time it is set, since a tracking area sends no enter for a pointer already inside it. The hold is one sleep for what is left, so nothing runs while the pointer is away; the hold used to wake every 100 ms to ask where the pointer was (issue #34).

### D357. Recording wins over Ready, Paused and the permissions nudge

Where: `Sources/Awaaz/Preview/MiniPillStatus.swift` (MiniPillStatus.recording)

D225 extended: while a meeting records, the mini pill says Recording with the call app's name, or Meeting for a meeting started with no app to name (ADR 0017 D50), unless a take is in flight, which wins as it does over Paused, so a take mid-call shows as the take and the pill goes back to Recording when it ends. Recording wins over Ready and Paused, and over the permissions nudge, so the person always sees that a call is being written down. The pill does nothing on a click while recording: one stray click would end the transcript, and Stop sits in the menu. It shows no running time, which would need a timer (ADR 0012 D62).

### D358. Delete All waits while a meeting records

Where: `Sources/Awaaz/App/AppState.swift` (AppState.deleteWaitsForTheCall), `Sources/Awaaz/Pages/PrivacyPage.swift` (PrivacyPage.deleteButton)

While a meeting starts, records or finishes, Delete All stays off and its row says it becomes available once the call stops. Deleting the meeting under the coordinator would leave it recording into nothing, every later line refused. The confirmation's action checks the same rule, so a call started while the sheet is open is safe too. Export All still uses the history and export checks from ADR 0007 D108 and can write lines heard so far. History reloads when a meeting ends and when retention removes meetings (ADR 0007 D109).

### D359. The menu records a call app and stops it

Where: `Sources/Awaaz/MenuBar/MeetingMenu.swift` (MeetingMenu), `Sources/Awaaz/MenuBar/MenuContent.swift` (MenuContent.meeting)

Below the listening toggle the menu offers Record <App> Call for each app using a microphone (ADR 0010 D102) while nothing records, then a start by hand, Record Meeting in <App> or Record Meeting (ADR 0017 D50). While a meeting records it shows one line, Recording <App> call, or the call's title from the calendar (D423), with the time since it started as of when the menu opened, and Stop Recording. While a meeting starts or finishes its line says so, without a button, and a meeting that failed to start says why until the next try. Titles follow the menu's title case.

### D360. Announce the missed take count with Today

Where: `Sources/Awaaz/Window/Sidebar.swift` (Sidebar.row)

SwiftUI's combined sidebar label is an AXUnknown element on macOS 27 and drops its accessibility value. Include the missed take count in its label so assistive technology gets the same warning shown by the sidebar badge.

### D361. A call line no pass has sorted reads as Them

Where: `Sources/Awaaz/Meetings/MeetingConversation.swift` (MeetingConversation.init)

A meeting reads as turns: lines in a row from one voice join into one turn, timed by its first line. Once a turn has run 40 s, it ends after the next line that ends a sentence (a period, question mark, exclamation mark, ellipsis, danda or CJK full stop, past any closing quote, bracket, brace or guillemet, and not after a title such as Dr. or an e.g.; a number such as 10.30 mid-line never ends one), and the same voice goes on in a new turn with its own time; on the page and in Copy as Markdown each such turn reads as a paragraph. A turn breaks only between lines, and only where a sentence ends, so no paragraph starts mid-sentence; a turn whose lines never end a sentence runs on rather than break inside one. A turn under 40 s stays one paragraph through its pauses, so a short answer with a breath in it is not cut in two. Without the breaks, a 57-minute standup with only You and Them put 93% of the other side's words in 6 turns, one of them 16 minutes and 2,544 words long under a single time: every voice on the call reads as Them until a pass sorts it, so a run of short paragraphs with their times is the most the page can show. Each line is a piece the cutter ended at a 0.6 s pause or after at most 10 s (ADR 0003 D195), so a line's end is where the speaker paused, and a break there falls at a pause; 40 s is about four of the longest lines. While a meeting is recording, a You line can be stored after call lines that started later (ADR 0017 D4 holds it back on speakers), and the store keeps lines in start order, so rebuilding the turns by time alone could move a paragraph the person already sees: Them starts one at 0:41, a You line at 0:38 lands, and the turn rebuilt from 0:39 swallows 0:41. So while one meeting stays open on the page, every line that has started a paragraph keeps starting one; the late line wins only by splitting the paragraph it lands in, never by joining or moving one. Opened afresh, as on the saved page after it is closed and reopened, and in `awaaz meetings show`, the order is final and the turns read by time alone, so a meeting with a late line can read with one paragraph start fewer there than it did live. An earlier draft also broke at any pause of 1.5 s, and at 40 s even mid-sentence: it cut short answers in two and started paragraphs halfway through a sentence. A line from the You track, from the speaker the pass named as you, or from the speaker the You track's lines point at, is You, so You still reads as the person's own voice after they rename it (D373). A call line with a sorted speaker reads as that speaker's name, else Speaker N. A call line no speaker pass has sorted (the pass has not run yet, or the call had one voice) reads as Them, the side of the call that is not you, so no line shows without a name. The people line lists You, then the call's speakers in label order, then Them when any line has no speaker.

### D362. Search in a meeting lists the lines that match

Where: `Sources/Awaaz/Meetings/MeetingConversation.swift` (MeetingConversation.found(_:)), `Sources/Awaaz/Meetings/MeetingTurnView.swift` (MeetingTurnView.text)

Search inside an open meeting matches each line, case and accents ignored, and lists the matching lines alone with their speaker and the time of the turn that holds them, the time the transcript shows beside that line, the words washed in the voice color. A meeting can be hours long, so a short list finds a line faster than marks scattered through the whole transcript. Choosing a line shows it in the transcript (D366).

### D363. Copy as Markdown is a heading and one paragraph per turn

Where: `Sources/Awaaz/Meetings/MeetingConversation.swift` (MeetingConversation.markdown())

A heading with the title; a line with when, how long and who; the interrupted note in italics when there is one; then one paragraph per turn: the speaker in bold, the time from the start of the call in parentheses, the text. Paragraphs rather than a table or a list, so it reads the same pasted into a notes app, a chat or plain text. Times count from the start because the transcript shows them that way. A speaker's name is the person's own text since they can rename it (D373), so in the bold labels and the who line a backslash, asterisk, underscore, backtick or opening bracket in it is escaped with a backslash: a name like `*Dev*` reads as typed instead of closing the bold early or turning into emphasis or code.

### D364. The Meetings page model gets the store after recovery

Where: `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel), `Sources/Awaaz/App/AppState.swift` (AppState.openStore)

The page's model is `transcripts`, since `meetings` is the coordinator. It gets the store only after the coordinator has marked unfinished meetings interrupted (ADR 0017 D12, ADR 0007 D107), so a meeting a crash left recording never shows as live. The list reads 200 meetings at a time, each with its first and latest line, and reads more, off the main thread, as the last row appears. At launch the first 200 are read off the main thread before the model gets the store (MeetingsModel.take(_:)), since that read goes over every line of them (ADR 0007 D121). The pruner reloads it with history.

### D365. Delete waits for the call to stop, and undo lasts until the window closes

Where: `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.canDeleteOpen, MeetingsModel.deleteOpen(undo:))

Lines and speakers are still being written to a meeting recording or sorting, and a line for a meeting that is gone fails (ADR 0007 D106), so Delete is off until the call stops, and its help says so. Delete asks nothing, like a take's: it removes the meeting with everything stored for it and registers Undo, which puts it back under its own ids (ADR 0007 D110) and opens it again. As for takes (D322), Undo lasts until the window closes. When the store cannot put the meeting back, the reason stays on screen and Undo is registered again, since it holds the only copy; that waits for the undo under way to end, or it would be registered as a Redo.

### D366. A found line shows in place, washed

Where: `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.reveal(_:)), `Sources/Awaaz/Meetings/MeetingDetailView.swift` (MeetingDetailView.land(on:with:))

Choosing a found line clears the search, washes the turn holding it as picked and scrolls it to the middle of the transcript. The wash stays until the next search or meeting, so the eye finds the line after the scroll.

The results take the transcript's place, so choosing one builds the transcript anew. A scroll asked for while SwiftUI is still laying the new transcript out makes it build and measure every turn on the way: over half a second in a two-hour meeting. So the page lays the window out first, asks for the scroll and lays out again, all in one pass of the run loop: from a page that is laid out SwiftUI estimates the way and measures only the turns around the line. Without the first layout about 1 jump in 11 still measured the whole way. Without the second about 1 in 6 drew the start of the meeting for a frame before the line; with it none of 344 did, where about 1 in 9 had before this. In a few the line shows 1 pt off for a frame. The view that finds the window sits on the page, not on the transcript, because a view made with the transcript is not in the window yet when the scroll is asked for. The tests hold the landing place, not the speed: in their off-screen window the long way never shows (77 ms to a near line, 95 ms to a far one in 4,000 lines), so only a release build on a real screen can measure it. Keeping the transcript alive and hidden under the results was as fast and was not taken: it would have to be kept from VoiceOver, the keyboard and Delete, and clearing a search would no longer show the transcript from its start.

### D367. The page follows a call by observation, not a timer

Where: `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.follow(_:))

While the page is on screen it observes the coordinator's full phase, including the persisted transition to sorting, its counts of stored lines and of speaker writes (ADR 0016 D28) and the title the calendar gave the call (D423), and reads the list and the open meeting again on each change, the first included, off the main thread (D424). So a call being recorded sits at the top with its latest line, its transcript grows as lines are stored, and the page reads the store again each time it appears, which catches deletes made on the Privacy page. Nothing runs while nothing changes, and nothing at all while the page is not shown.

### D368. A meeting opens in place of the list

Where: `Sources/Awaaz/Meetings/MeetingsPage.swift` (MeetingsPage)

A click opens a meeting in the page; the back chevron, hanging in the margin like the Takes day arrows, or Escape returns to the list. A list and transcript side by side was rendered and dropped: in the smallest window the rows cut to a few letters and the transcript had no room. Opening in the row, as a take does, was dropped because a transcript can be hours long.

### D369. Other parts of the app open a meeting through openMeeting

Where: `Sources/Awaaz/Meetings/MeetingsPage.swift` (AppState.openMeeting(_:))

Opens the meeting on the Meetings page and brings up the window, or asks for it when it is not open yet, as Open Takes does. A meeting that is gone opens the list. The Saved card's Open button uses it.

### D370. The meeting header

Where: `Sources/Awaaz/Meetings/MeetingDetailView.swift` (MeetingDetailView)

The Takes header layout: title and subtitle on the left, the subtitle naming the day as the list does (Today, Yesterday, then the date); Copy as Markdown, Delete and the search on the right, or under the title when the window is too narrow. While the call records, the subtitle reads Recording since the start time, without the date or a duration: the duration would move only when a line arrives, and the shorter line keeps the actions beside the title in the standard window, as for a finished meeting.

### D371. The transcript follows new lines only from the bottom

Where: `Sources/Awaaz/Meetings/MeetingDetailView.swift` (MeetingDetailView.transcript), `Sources/Awaaz/Brand/Brand+Meetings.swift` (Brand.Meetings.followSlack)

A meeting being recorded opens at its newest line and keeps the newest line in view as lines arrive, but only while the reader is within 24 pt of the bottom; someone who scrolled up to read stays where they are. A finished meeting opens at its start.

### D372. A turn reads as one accessibility element that says its words

Where: `Sources/Awaaz/Meetings/MeetingTurnView.swift` (MeetingTurnView)

A turn's words are selectable, and a selectable text drops out of a combined accessibility element on macOS 27: the E2E run read each turn as only its time and speaker, so VoiceOver would have skipped every line. The turn is one element instead whose label says the speaker, the time and the words; the words go in the label, not the value, because the element comes out as AXUnknown, which drops its value (as in D360). A found line reads the same way.

### D373. A speaker is renamed from its name, for every line at once

Where: `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.rename(_:to:undo:), MeetingsModel.canRenameOpen), `Sources/Awaaz/Meetings/SpeakerNameButton.swift` (SpeakerNameButton), `Sources/Awaaz/Meetings/SpeakerRenameView.swift` (SpeakerRenameView), `Sources/Awaaz/Meetings/MeetingPeopleLine.swift` (MeetingPeopleLine), `Sources/Awaaz/Meetings/MeetingTurnView.swift` (MeetingTurnView.speaker)

Each name in the people line and on every turn is a button that opens a small popover under it: the name in a field, selected, Rename as the default button and Cancel on Escape, with a line saying how many lines take the name. For Them a line above it says Them is everyone else on the call, not yet sorted by voice, because until the speaker pass sorts a call every other voice reads as Them, and one person's name typed there would name the whole team; the rename still goes ahead, since in a one-to-one call Them is one person. The name reaches every line of that voice in the meeting at once, since the lines point at one speaker row (ADR 0007 D102), and is stored with the person as its source. You and Them have no speaker of their own until the first rename gives them one (ADR 0007 D111). A blank name or the same name changes nothing. A name another voice already has asks nothing and shows both under it, as two voices with their own turns, since joining two voices into one is a separate choice. Renaming waits, as Delete does (D365), for the call to stop and its voices to be sorted, because the speaker pass replaces every speaker (ADR 0007 D105); until then the names are not buttons a click acts on, and their help says so. Undo puts the meeting's speakers back as they were, and which lines each held, through the pass's own replace, so a voice the rename gave a speaker reads as You or Them again; Redo names it again, and as for Delete it lasts until the window closes. At rest a name draws as the plain text it replaced: in the people line each name carries the separator after it in the same text run, because a name and its comma drawn as two runs opened a hairline gap before the comma, and the wash sits behind the name alone. A name washes with the hover fill under the pointer and stays washed in the selection tint while its popover is open, as a picked row does, so the eye keeps which voice the field names; the popover's field and buttons are the shared controls (D27). The click target reaches 4 pt above and below the name without moving it, since the names are 11 and 12 pt text. The new name fades in (D14). The people line wraps between names, its separators from the list format, so a long call's people never run off the page. VoiceOver reaches the rename through a Rename action on the turn, which reads as one element (D372), and through the people line's names, which are buttons of their own.

### D374. A typed speaker name is one line of at most 80 characters

Where: `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.speakerName(_:), MeetingsModel.nameLimit), `Sources/Awaaz/Meetings/MeetingPeopleLine.swift` (MeetingPeopleLine, WrappingLine), `Sources/Awaaz/Meetings/SpeakerNameButton.swift` (SpeakerNameButtonStyle)

A name pasted into the rename field can carry newlines and tabs, which would break a turn's one-line label and Copy as Markdown's paragraphs, so before it is saved every run of whitespace becomes one space and the ends are trimmed; the popover compares the same cleaned name, so a name that cleans to the one it has changes nothing. It is cut to 80 characters, longer than any real name and short enough that a paste of a paragraph cannot become a speaker. A name still wider than the pane truncates at its end: each item in the people line is one line, and the wrapping line offers an item wider than the row the row's width instead of its ideal width, so it truncates on a row of its own instead of running past the pane. The name's wash is sized by the same one-line name, so it covers the truncated name and no more.

### D375. While a call records, the menu bar item is the call

Where: `Sources/Awaaz/MenuBar/MeetingStatusLabel.swift` (MeetingStatusLabel), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.Look, AwaazStatusItem.apply(), AwaazStatusItem.showMenu()), `Tests/AwaazUITests/FeatureTests.swift` (Features.theItemIsTheCallWhileItRecordsAndPausedShowsPlain), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive)

While a meeting records, the item is a filled capsule in a neutral ink with the minutes and the Awaaz mark; paused, it is plain again with the pause glyph and the minutes dimmed. Orange stays the system's microphone dot and red is never read as recording audio. The capsule is the meeting, not a status (ADR 0010 D22): a take mid-call leaves it alone, and it shows even with Show in menu bar off, since a call being written down is always in view. A click opens the panel (D378), not the menu. The menu stays a right-click or Control-click away, and the panel's ellipsis button opens it too, so Settings and Quit are always reachable; it is attached to the item only between calls, since an attached menu takes every click. When the meeting ends the item is the plain icon again.

### D376. Meeting sizes, inks and type in one place

Where: `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting)

The capsule, panel and tag sizes from the v3 design. The capsule is 20 pt high, so the bar's own padding shows around it. Its ink is near black in light and near white in dark, the bar's own text colour, with the opposite ink for its text; the minutes use tabular figures so the capsule does not change width as they count.

### D377. The panel and the tag drop from the item; the item changes at once

Where: `Sources/Awaaz/MenuBar/MeetingWindow.swift` (MeetingWindow), `Sources/Awaaz/MenuBar/MeetingStatusLabel.swift` (MeetingStatusLabel.face), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.dropRise), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (MeetingLive.pauseAndResumeChangeTheItemAtOnce), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.aClosingPanelLeavesAccessibilityAsItStartsToFade, MeetingLive.element(at:in:), MeetingLive.lies(_:in:at:)), `Tests/AwaazTests/SavedCardTests.swift` (MeetingWindowReachTests.aLiftStopsTheDropFromLanding)

The panel and the tag are borderless panels at the pop-up menu level that never activate the app. Each moves as a whole window, so the system shadow moves with it: it fades in over 120 ms while dropping 6 pt over 240 ms on a fast-settling curve, and leaves by lifting 8 pt while it fades out over 110 ms, the way a menu goes. With Reduce Motion both only fade, over 150 ms. Pause and Resume change the item in one frame, as menu bar items change. Any fade between the two looks passes a frame where the text matches the half-faded capsule: a plain cross-fade did at 41 and 62 ms, and flipping the inks at 40 ms still left the dimmed minutes at 1.0:1 against the capsule at 61 and 82 ms (motion strips, 2026-12-03, and design review, 2026-12-04). A window leaves Accessibility the moment it starts to lift, the panel, the tag and the cards alike (DropCard): it stops being an element, has no children and answers no hit test, so it is gone from the app's window list and from hit testing at once, and anything that finds the panel through Accessibility finds an open one (ADR 0013 D415). `aClosingPanelLeavesAccessibilityAsItStartsToFade` checks this on the panel as soon as the click that closes it returns: no window holds it, the app's window list does not have it, and the element at the spot where its End button was is not in it, though the same spot finds the panel while it is open. `aLiftStopsTheDropFromLanding` checks the element and its children on a lifting window in the unit tests. AppKit declares the hit test nonisolated, unlike the other two, so nothing promises it is asked on the main thread; the window keeps whether it is lifting in an atomic flag that follows its motion, and the hit test reads that flag, which is right on any thread. `MainActor.assumeIsolated` there would stop the app if a hit test ever came from another thread. The window posts no notification that its elements are gone, so this does not move VoiceOver's focus, and a client that already holds one of its elements may still press it until the window is ordered out; neither was measured. A mouse click still lands during the fade. The panel still holds the keys through its fade, until it is ordered out, so a close ends when the window is off the screen and the keys are back (ADR 0013 D415). Before, a closing window stayed listed, with all its controls, until its fade ended.

### D378. The panel: the lines, the dictation divider, Mark, Pause and End

Where: `Sources/Awaaz/MenuBar/MeetingPanelContent.swift` (MeetingPanelContent, MeetingPanelContent.lines), `Sources/Awaaz/MenuBar/MeetingPanelRow.swift` (MeetingPanelRow), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.linesHeight, Brand.Meeting.highlight), `Sources/Awaaz/MenuBar/MeetingStatusLabel.swift` (MeetingStatusLabel.body), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.Look, AwaazStatusItem.openPanel(), AwaazStatusItem.closePanel(then:), AwaazStatusItem.end()), `Tests/AwaazUITests/FeatureTests.swift` (Features.thePanelShowsTheLinesAndItsControlsAct), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (MeetingLive.panelStates)

A click on the item while a call records opens a 324 pt panel hanging from it: the call app's icon and name, the minutes or Paused, the call's lines as Them and You (voices are told apart only after the call, ADR 0016), or on a Meet call by the name Meet marked speaking (D397), each in full (D384), a "Your dictation, not kept" divider where a take was held, a flag on a marked line, and Mark with its keys, Pause or Resume, and End. Each part is a section under a hairline, so a Screens row can go between the lines and the controls without moving either. The lines keep one height, 120 pt and their insets, and scroll inside it (D384), so the buttons never move under the pointer: when a row grew or left, the panel's height followed it and Pause and End jumped 17 pt in one frame (screen recording, design review, 2026-12-04). Paused, the lines go grey and Mark is off. The panel takes the keyboard without activating the app; Escape or a click elsewhere closes it, and so does a take (D382). With Full Keyboard Access on, a window that becomes key focuses its first control, which drew a focus ring on the menu button whenever the panel opened by mouse; the panel's first responder is its hosting view, which declines, so the window keeps it and Tab still moves into the buttons (probe, 2026-12-04). End lifts the panel before it stops the recording, so the item turns back only after the panel has gone; stopping first froze the panel half faded for 70 ms (screen recording, 2026-12-04). Mark and End close it first, and Pause leaves it open to show the change. While it is open the item is highlighted as it would be for a menu, with the bar's own 22 pt fill, 11% black or 18% white, drawn by the item's label: the status button's highlight draws nothing behind the app's own label (screen recording, 2026-12-04). The fill is a capsule with the same 1 pt ring all round the capsule inside it; the bar's 5 pt corners left wedges at the capsule's ends (design review, 2026-12-04).

### D379. The mark tag hangs from the item for as long as the mark is held

Where: `Sources/Awaaz/MenuBar/MeetingPanelContent.swift` (MeetingMarkTag), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.showTag(_:))

"Marked at 31m" with a flag, in a small tag under the item while the coordinator holds the mark (ADR 0017 D21); the item itself does not change, and the tag takes no clicks. A mark from the panel waits for the panel to lift before its tag drops, so the two are never on screen together.

### D380. Panels hang under the item, or from the screen's top right

Where: `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.place(_:size:), AwaazStatusItem.spot, AwaazStatusItem.openPanel()), `Sources/Awaaz/MenuBar/DropCard.swift` (DropCard.Place.hanging(_:under:in:display:)), `Tests/AwaazTests/SavedCardTests.swift` (ItemSpotTests), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.aCallLivesInTheMenuBarFromStartToEnd)

Centred under the item, 6 pt below it, and kept 8 pt inside the screen's visible frame. On a notched Mac with many items the item can sit behind the notch, where its window is not visible; then panels hang from the screen's top right. The panel keeps one height (D378), except when the people line comes or goes (D397): then it hangs again at its new height, from the same spot. The panel's hosting view reports only its intrinsic size, which measures the content before the first placement without letting it resize the window. With no sizing options its fitting size is zero, so the panel opened with its left edge under the item's centre and jumped back half its width when the drop settled (screen recording, 2026-12-03).

### D381. Meeting panels use the popover material, masked

Where: `Sources/Awaaz/MenuBar/MeetingSurface.swift` (MeetingSurface), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.continuousReach, Brand.Meeting.base)

The panel and the tag sit on the system popover material blended behind the window, shaped by the material view's mask image, since a material blended behind the window ignores SwiftUI clipping. The mask is a continuous rounded rectangle stretched from its centre, with caps of 1.53 times the radius, where a continuous corner ends, so the stretch never bends a curve. The pill's two hairlines (D5) edge it on any wallpaper and with Increase Contrast. The window background at 90% lies over the material, since the panel hangs over whatever window is under the bar: bare, the popover material went to #9F over a black window in light mode and #8B over a white one in dark mode, which left Them at 2.0:1 and the lines at 2.8:1 in dark mode. With the base, over black and white windows in both modes, Them holds at 4.3:1 or better, the lines at 11.5:1 or better, and the orange You at 3.0:1 or better, what it has on plain white (probe, 2026-12-04).

### D382. A take closes the meeting panel at once, and the panel does not open during one

Where: `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.giveWayToTake(), AwaazStatusItem.clicked()), `Sources/Awaaz/MenuBar/MeetingWindow.swift` (MeetingWindow.vanish()), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.aTakeMidCallLandsAndStaysOutOfTheMeeting)

The meeting panel is a nonactivating panel that becomes key, so Escape and a click away close it (D378). While it is key it holds the keyboard of the app in front. Which app Accessibility then reports as focused depends on Awaaz's other windows, as E2E run 48423645569 (2026-12-09) measured at the end check that the app stayed in the background (ADR 0013 D137): in a session with Awaaz's main window open, `aSecondClickAndEscapeCloseThePanel` ended while its panel was still fading and passed it, so there the app in front is reported, and a take reads the right field; in a session where the panel is Awaaz's only window, three tests that ended the same way failed it, so there Awaaz is reported until the panel is ordered out (ADR 0013 D415). E2E run 48467022911 (2026-12-09) speaks against the main-window half: a click closed the panel with the main window open, and checks every 50 ms through its fade found Awaaz still reported, so which app is reported there while the panel is key is not settled (ADR 0013 D415). A take pressed while the panel is key reads its press only once the panel has given way (ADR 0006 D46). Either way a take's Command-V, posted to whoever holds the keys (ADR 0005 D248), lands in the panel: with the panel open, a take's press left it the app's key window for as long as the test waited, 5 s (E2E, 2026-12-04, in a session with the main window open). When a take begins, the item orders the panel out at once, without the lift, so the keys go back before anything can be pasted; a panel still lifting after Escape goes too, since it keeps the keys until it is ordered out. A click on the item opens nothing while a take is in flight, from the press until the take is stored, since a panel opened then would take the paste. The panel leaves without motion because a key press sent it away.

### D383. The meetings section offers the calendar while it is undecided, to someone who records calls

Where: `Sources/Awaaz/MenuBar/MeetingMenu.swift` (MeetingMenu, MeetingMenu.calendarTitle), `Sources/Awaaz/MenuBar/MenuContent.swift` (MenuContent.meeting), `Sources/Awaaz/App/AppState.swift` (AppState.calendarAccess, AppState.watchCalendarAccess(), AppState.refreshCalendarAccess(), AppState.askForCalendar()), `Tests/AwaazTests/MeetingMenuTests.swift` (MeetingMenuTests.theCalendarIsOfferedOnlyToSomeoneWhoRecordsCalls), `Tests/AwaazUITests/FeatureTests.swift` (Features.theMenuOffersTheCalendarUntilChosenAndTheNextCallTakesItsEventName), `Tests/AwaazE2ETests/CalendarNamesTests.swift` (CalendarNames)

While Awaaz has not been allowed or refused the calendar, the meetings section ends with Name Meetings from Calendar..., in the menu's title case, with the ellipsis since the system's prompt follows. It says what the person gets, not the permission's name. Last in the section, below the Record or Stop items, since recording is what the section is for. It shows only while a call app is listed, a call is being recorded, or a meeting has been saved, so someone who only dictates is never asked for their calendar. Choosing it asks, and after either answer the window opens on the calendar's card in Settings, Meetings (ADR 0017 D68). Once the person has chosen either way the item is gone; the card says how to change the choice, which is System Settings' job. The item shows the access Awaaz keeps, read at launch, each time Awaaz becomes the active app and after the person is asked (ADR 0017 D29); opening the menu reads that kept answer and asks the system nothing, unlike the call apps, which are read as the menu opens (ADR 0010 D102). So a choice made in System Settings shows the next time the person comes back to Awaaz.

### D384. The panel's lines scroll the whole call, follow it from the bottom, and Latest brings them back

Where: `Sources/Awaaz/MenuBar/MeetingPanelLines.swift` (MeetingPanelLines, MeetingPanelLines.edges, EnvironmentValues.latestPresses), `Sources/Awaaz/MenuBar/LinesFollow.swift` (LinesFollow), `Sources/Awaaz/MenuBar/OverlayScroller.swift` (OverlayScroller, OverlayScroller.Pin.wheeled(by:across:precise:began:), OverlayScroller.Pin.covers(_:), OverlayScroller.Lander, OverlayScroller.Pin.land(_:), OverlayScroller.Pin.frame(at:), OverlayScroller.Pin.viewDidMoveToWindow(), OverlayScroller.Lander.moved(from:to:by:in:), LinesScroller), `Sources/Awaaz/MenuBar/LinesLanding.swift` (LinesLanding), `Sources/Awaaz/MenuBar/LinesMoves.swift` (LinesMoves), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.edgeFade), `Tests/AwaazTests/LinesFollowTests.swift` (LinesFollowTests), `Tests/AwaazTests/LinesScrollerTests.swift` (LinesScrollerTests), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (MeetingLive), `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.trackpadScrollers), `Tests/AwaazUITests/MeetingPanelBenchmark.swift` (MeetingPanelBenchmark), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.theLinesScrollBackAndLatestFollowsAgain, MeetingLive.pause)

The panel showed only the newest rows that fit and cut each line at three lines, so a long line ended in an ellipsis and nothing said earlier could be read (the owner, comparing it with Granola during a call, 2026-12-04). Now the lines are every row of the call, oldest at the top, in a lazy stack in a scroll view, each line wrapped in full. The panel opens at the newest line. While the reader is at the bottom, within 6 pt, a new or grown row scrolls the list to it, and the new row rises 6 pt as it fades in, together over 160 ms on the panel's settle curve: one after the other, the room stood empty for 130 ms before the row came (design review, 2026-12-04). The new row is part of the scrolled list, so it moves with it and cannot cross the row above. Once the reader scrolls up, by the wheel, the trackpad, the scroller or Accessibility, nothing moves the list: new rows land below what is being read. A round down-arrow button then rises over the bottom of the lines, centred, as Granola's does. It fades in over 100 ms while it rises over 160 ms, and the lines clear around it, fading out within 8 pt of its edge: with one timing the half-clear disc showed the arrow and the letters under it together for three frames, and the letters ran into its ring at full ink (design review, 2026-12-04); a click scrolls to the newest line over 300 ms on the panel's settle curve and the list follows again, and scrolling back to the bottom by hand does the same. Only a marker counts as the reader: a person's scroll phase, AppKit's live scroll, which a wheel, a trackpad or a drag of the scroller starts, or the scroller's own word that it moved the list, by the pointer or by Accessibility. A catch-up to a new line, or Latest's jump, goes on to the bottom through any move with no marker, and a move during the list's own scroll animation is the list's. On this Mac a wheel notch and a wheel scroll with no phase report a person's phase, the keys do not reach the lines, and Accessibility sets the scroller with no phase in one move (offscreen probe, 2026-12-08), so the scroller marks Accessibility's moves itself. On GitHub's Mac too, none of 52 key presses sent to the panel moved the lines (GitHub E2E scroll probe, 2026-12-09). The scroller is the panel's own: OverlayScroller puts LinesScroller, an NSScroller subclass, on SwiftUI's scroll view in the overlay style, and again whenever anything replaces it, since a replaced scroller would mark nothing. An Accessibility set, increment or decrement of it, or its action, that moved the list marks the list once, and nothing else does, so the list's own scrolls, which move the clip view and are only reflected in the scroller, mark nothing. After such a move it posts the scroll view's own live scroll start and end, the pair a knob drag gets, so SwiftUI is told a gesture moved the list, and OverlayScroller does not hear that pair as a second marker. Scroll to visible and the scroll area's page actions move the list with no marker at all, so while VoiceOver or Switch Control is on, as NSWorkspace reports at each geometry report, a move up with no marker while following stops following and holds (below). Voice Control and other tools that scroll a row into view are not detected, and such a move of theirs is taken back as the list follows. Before, the reader always won: a move up that left the list further from the bottom than before, and more than 6 pt from it, stopped following whatever the phase, and while the list's own scroll was under way a move up was excused only up to the size the rows had been seen to lose. On a busy Mac, with ten CPU burners, the lazy stack near the bottom measured a row, fell back to its estimate and measured it again for about ten rounds, and the offset bounced 26 to 131 pt with it. The scroll view reported these changes merged: the old place it gave was often not the last new one, so a shift came with no shrink or bigger than the shrink it had reported, and Latest's own animation stepped back 22.5 pt just before rows on its way were measured; a review had found the shift can also come before the rest of its shrink or in the same report as a new line (stand-in review of #87, 2026-12-08). Each read as the reader, and the list stopped 121 to 208 pt short of the newest line with Latest showing (offscreen test under load and log, 2026-12-08); read the same way, a catch-up after a 3 pt nudge up had stopped 23 pt short every time on the owner's Mac (offscreen test, 2026-12-08). Sizes cannot tell the rows from a reader in such reports: after rows above shrink and are measured again, the list can stand further from the bottom with no one scrolling. The cost: a move with no marker made while following is taken back as the list goes on to the bottom, unless VoiceOver or Switch Control is on (below). So rows measured again never count as the reader without one of them on. Nor does a move with no phase back to exactly the offset where the list's own last scroll began, until that scroll reports its phase, comes to rest, or the person moves: in the running app an animated catch-up reported its target, then its starting offset again as the animation set out, and only then a phase, so the move back read as the reader's, following stopped, and the list came to rest 7 pt short with Latest showing, in 2 of 3 E2E runs on this Mac (app log, 2026-12-07). While following is off, a move with no marker that leaves the list away from the bottom, while it has no scroll of its own under way, also holds the list there: the scroll position is set to where the move left it, unless the scroll view already counts the move as the person's. A wheel or trackpad scroll counts as the person's, but the scroller's value set through Accessibility does not, so at the next change of size the scroll view put the list back at the bottom, every time offscreen and now and then in the running app. There, Latest pressed while the list went back stopped 12 pt short with Latest still showing, and its end-to-end test failed on GitHub's Mac (offscreen test and GitHub E2E run, 2026-12-08). The list's own scroll counts as under way from the moment it is asked for until it comes to rest or the person scrolls, not only while it has a request standing: a step up of a catch-up on a long call stopped following and cleared the request, the steps after it were held, and the list stopped 150 pt short of the newest line (offscreen test, 2026-12-08). A move that also changes the size is not held, since rows measured above move the offset with them. At rest away from the bottom with following off, the list is held where it rests too: a scroller move made after a catch-up reached the bottom, before it came to rest, stops following while the position still points at the bottom, so the next line would pull the list back down (review, 2026-12-08). With Reduce Motion, a scroll the panel makes without animation counts as at rest as soon as it moves the list: after the scroller had been held, a press of Latest made without animation landed 11 pt short, crept to 7 pt short, and stayed there, since no rest came to ask for the rest of the way (offscreen test, 2026-12-08). Otherwise LinesFollow tells the reader's moves from the list's own by the scroll phase. A move while the person tracks, interacts or decelerates is the reader's: any such phase turns following off until the scroll ends. Whether it comes back on then is decided by the person's own input, not by where the reports put the list: only if the person's last input in the scroll went toward the bottom and a report since that input, or the end itself, found the list at the bottom, so a line that lands while they scroll back down is caught up once the scroll comes to rest (review, 2026-12-04). The input is each wheel or trackpad event over the lines, which a local event monitor on OverlayScroller's pin reads by the sign of its vertical delta, a flick's momentum included, since it carries on the person's own move; and each move of the scroller, whose way LinesScroller reads from the clip view's origin before and after its own call. Only an event in the panel's window whose point falls inside the lines' scroll view counts: a wheel over the header, Mark or the chips scrolls nothing, and read by the window alone it set the way the next scroll would end with (review of #123, 2026-12-10). A delta of zero, as a trackpad's began and ended events carry, says nothing, nor does an event that moves more sideways than up or down, the same test DaySwipe makes for a swipe between days. A trackpad's precise deltas jitter as the fingers settle and lift: a scroll up whose last event was 0.3 pt down read as a scroll down, and from within the 6 pt slack the list was pulled back to the bottom (Python port, review of #123, 2026-12-10). So with precise deltas the way turns only once the events the other way add up to 2 pt since the last event the current way: above the sub-point to 1 pt a lift leaves, below the several points each frame of a deliberate move carries, and a slow drag the other way in half-point steps still turns it after four. A threshold on each event alone would drop every step of such a drag, so a scroll down to the bottom and then a slow drag up of 30 pt kept the way down and pulled the list back (Python port, 2026-12-10). A mouse wheel without precise deltas does not jitter, so each of its steps counts. A trackpad's touch, its may-begin or began event, clears the way left from before it, unless a scroll is already being read, as when a touch stops a flick, which keeps the flick's way. The pin clears it at the touch, not LinesFollow when it starts reading, since the monitor sees a gesture's first event before the scroll view starts its live scroll or reports a phase, and a mouse wheel's step is its own first event. A scroll with no input at all, such as fingers resting on the trackpad, keeps following as it was only when it ends at the bottom; one that ends away from it stops following and holds. So if the monitor ever misses a person's scroll up, for whatever reason, the list stays where they put it: before, a scroll from the bottom to 267 pt above it with no input recorded was pulled back to the bottom as it ended (review of #123, 2026-12-10). So a notch up never turns following back on, whatever its reports say, and nothing pulls the person back down. Before, the reports decided it: a move counted as toward the bottom only when the offset rose, the bottom did not move up the list and the distance to it fell; any other move of the offset reads as away unless it ends at the bottom. Read from the offset alone, a notch up of 40 pt that came in one report with rows above measured 100 pt taller raised the offset, read as a move down, and the list went back to the bottom as the notch ended (review of #123, 2026-12-09). Read from the distance alone, a row measured taller at the bottom and then a notch up of 40 pt in one report with a 60 pt fallback shrink below, the bounce above, brought the bottom nearer, read as a move down, and the list was pulled 60 pt back down as the notch ended (re-check of #123, 2026-12-09). Erring toward away costs a press of Latest; erring toward down pulls the reader off the line they were reading. All three rules, by the offset, by the distance and by both, rest on one assumption: that the scroll view's reports alone, the offset, the content's height and the height in view, tell whether the person's gesture ended at the bottom. Rows measured again change the same three numbers in the same reports, so they cannot: from the bottom of a 133 pt view, a notch up of 40 pt that came in one report with a 131 pt fallback shrink below read as at the bottom, the regrow after it left the offset where it was and was not read as a move, and the list was pulled 40 pt back down as the notch ended; with the shrink's clamp of the offset in the same report or its own, it was pulled 131 pt (Python port of the rule, re-check of #123, 2026-12-09). The person's input is not in those reports, so rows measured again cannot change it. Ported to Python, the input rule passed every LinesFollowTests case and the 18 counterexamples, and in 20,000 random gestures with fallback bounces of 26 to 131 pt none whose last input went up asked to scroll down after it, against 1,152 under the rule by both (Python port, 2026-12-10). With the pin's reading ported too, 20,000 random streams of raw wheel events, with lift-off jitter, half-point drags, fallback bounces and one gesture in seven missed by the monitor, asked to scroll down after a last deliberate move up, or after a missed scroll that ended away from the bottom, 3 times, each after the person's last 2.6 to 3.4 pt went down to the bottom; against 2,553 with every non-zero delta read and no fail-safe, and 1,201 with a threshold on each event alone (Python port, 2026-12-10). The cost, taken when unsure: a nudge up within the 6 pt slack stops following, though Latest stays hidden until a line lands below; a notch up during Latest's jump or a catch-up stops following even when that scroll carries the list on to the bottom; and a scroll down that reaches the bottom in the same report as a row measured taller below ends short and stops following. Each costs a press of Latest. A scroll down that stops short in the same report as a shrink below can still read as at the bottom and follow on, which moves the list further the way the person was going, never back. The offscreen tests and benchmark call the scroll view's scrollWheel directly, which no event monitor sees, so their wheel helpers hand the pin the same delta, with a trackpad phase's precision and touch. No test proves the monitor itself hears a real wheel event: an NSEvent made from a synthesized CGEvent has window number 0 even with the window-under-pointer fields set, so the window filter drops it, and posting a real event to the app needs the event-posting permission, which a hosted test cannot count on (CI run, #123, 2026-12-10). The filter stays on the window number, since the window server routes a real wheel event to the window under the pointer, key or not, and AppKit dispatches it to a window only by that number, so a nonactivating panel in a background app scrolls at all only with it set; the monitor path is checked by hand after install. A move during the list's own scroll animation is not the reader's. The rule does not wait for the scroll phase to end that animation: SwiftUI can leave the phase at animating for good, and in the scroll probe an Accessibility page up 3 ms after Latest's jump landed left it there for 296 s, so the next lines were taken for the list's own move and none was followed (GitHub E2E scroll probe, 2026-12-09). So with the phase at animating, the list's own scroll, a catch-up or Latest's jump, is in flight from its request only while each report takes the list further down and leaves it short of the bottom. It ends at the first report that does not: one at the bottom, within the 6 pt slack, where it was sent, or one that leaves the list no further down with no marker, as when rows above measured again shift it up or a change of size finds it unmoved. The rule then counts it as landed and, while following, asks again at once from that report instead of waiting: a catch-up asks for the bottom's point again, and a jump sends its own end row again by the rule below, never a point. With the phase at animating, a report never stops following, except that with VoiceOver or Switch Control on a move up with no marker stops it where it left the list, and while following is off a report asks for nothing, so otherwise only a marker stops following. A marker stops following, but the list does not always stay where the marker left it: in the scroll probe, an Accessibility set of the scroller made 1 to 69 ms after the panel's own scroll request, a catch-up's point or Latest's end row, was marked and held, and 40 to 105 ms after the set the list went back to that request's target, 6 of 6 (5 after a catch-up, 1 after a press of Latest), while sets made 71 ms or more after a request held, 5 of 5 (GitHub E2E scroll probe, 2026-12-09). After a catch-up the list went back with no geometry report, and the scroll view went on giving the offset the set had left. Catch-ups made without animation were put back the same way, 5 of 5, so it is not an animation still in flight. The move back is SwiftUI's own: in a diagnostic run that recorded the stack of each move of the clip view, SwiftUI's scroll view, 12 to 13 ms after the content's height changed, set its scroll target again from the catch-up's request (HostingScrollView.updateAnimationTarget) and moved the clip view back there through NSClipView's own scroll. Sets made 15 and 23 ms after a request were put back, while 11 others made 5 to 46 ms after one held, 8 of them through a change of height, and all 22 made 52 ms or more after one held, so what decides it is inside SwiftUI (GitHub E2E diagnostic, run 48428865044, 2026-12-09). Also left for a follow-up: a notch up during Latest's jump stops following, but nothing cancels the jump's own scroll animation, since a move while a scroll is read asks for nothing, so the list may still go on to the bottom under the person (review of #123, 2026-12-10). Until a follow-up keeps the list where a marker left it, a scroller move made within about 70 ms of the panel's own scroll can be undone, and the end-to-end test of Latest moves the scroller only while the call is paused, after waiting out the stand-in call's last line from before the pause, so no new line comes to put the move back. While following, a move with no marker that leaves the list short of the bottom asks for the bottom again, since the list's own steps and its rows' measuring come with no phase: from the top of a long call, Latest and a new line in one turn ended in three catch-ups as rows were measured, the list stopped at the first one's point, 138 to 199 pt short, and with no rest reported and nothing changing after it, it stayed there (offscreen test and log, 2026-12-07). A change of size is a new line only when the list was at the bottom, or catching up, and the offset did not move up: a wheel step up that measured taller rows above also changed the size, was taken for a new line, and the list snapped back down (review, 2026-12-04). A jump asks for no point until it reaches the bottom, comes to rest, or the reader moves: once the jump has moved the list, a change of size with the offset unmoved sends its own target, the end row, again, never a point worked out from estimated heights. Before the jump has moved the list its request is still on its way, and sending it again there left the list 12,271 to 12,475 pt short with Latest back (offscreen test, 2026-12-07). So a jump that lands short and reports no rest still reaches the newest line when the next one comes; asking for nothing there left the list short, Latest hidden and every later line ignored until the person scrolled (review, 2026-12-07). A line heard mid-jump is caught up the same way, or once the jump comes to rest. At rest at the bottom after a move up during its own scroll that the scroll then carried back down, the list does not follow, since the person's last input went up; Latest stays hidden there, since it shows only away from the bottom, and the next line brings it. It used to follow there, since that move had left Latest showing at the bottom, before Latest showed only away from it. Latest pressed within 1 pt of the bottom asks for no scroll, since a scroll that does not move never comes to rest (review, 2026-12-07). Rows not yet built are estimated, so from the top of a 3,000-row call each change of size on the way asked to catch up to a bottom worked out from estimates, that request replaced the jump's own, and the list stopped 4,181 to 12,475 pt short of the newest line in each of six runs (offscreen test and log, 2026-12-07). To follow and to catch up, the list scrolls to the content's bottom offset, its height and bottom inset less the height in view, read from the same geometry the follow rule reads, whenever it is 1 pt or more short of it, so no scroll it asks for stands still. Within 6 pt the reader counts as at the bottom, but the list still goes the rest of the way once a scroll comes to rest: rows measured during the person's scroll back down left it resting 6 pt short, with nothing to take it further (offscreen test, 2026-12-04). While the reader is scrolled up, the list's estimated height can shrink as a line is added, since rows not yet built are estimated, so the offscreen tests wait for the height to change, not to grow (offscreen test, 2026-12-04). Following by a scroll to the empty end row instead, the list landed up to 26 pt short of the bottom while new rows were being measured, and the catch-up scroll after it did not move and left the scroll phase at animating for good, so every later line was taken for the list's own move and none was followed (E2E log, 2026-12-04); offscreen, with that scroll put back for following and for Latest, a jump from the top of a 3,000-row call reached the end, but the next line was not followed and a second press did not scroll (offscreen test, 2026-12-07). The follow target is a point, not the bottom edge, since a scroll position set to the bottom edge does nothing when it already reads the bottom (offscreen test, 2026-12-04). The position is not reset before a scroll to the point it already holds: each scrollTo makes a new value, even to the same point, while a fresh position sent to that point equals the stored one, so it would read as no change (probe, 2026-12-07). Latest scrolls to the empty end row by its identity, which the scroll view places by building the rows around it: sent to the bottom edge instead, with nothing else asked on the way, it stopped 148 to 193 pt short of the newest line in 3 of 7 runs on the 3,000-row call, where the end row reached it in all 7 (offscreen test, 2026-12-07). It shows only while the list is more than 6 pt from the bottom, so its scroll always moves, and a second press with no new line since the last still scrolls (offscreen test, 2026-12-07). The list ends in that empty row, not padding below the last line: with padding in its place, a line taller than the panel was drawn half a pixel off, its text blurred (snapshot, 2026-12-04). The edges fade over 18 pt only where there is more beyond them, so a line cut by the edge is never at full ink; cut by the edge alone, a line showed sliced at nine-tenths ink in dark mode (frame strip, design review, 2026-12-04). The top deepens with the first 18 pt scrolled, and the bottom fades while the list is not following. Both ease in, 16% ink a quarter of the way and half at the middle, so the sliced tops of a cut line get little ink; a straight ramp left them at up to 31% (design review, 2026-12-04). The scroller flashes once as the panel opens, so the panel shows that it scrolls. The lines' scroll view keeps the overlay scroller whatever the Mac's Show scroll bars setting or pointing device, and takes it back whenever anything changes it: a legacy scroller, shown with the setting at Always or a mouse attached, narrowed the lines' view from 300 to 283 pt and cut the last letters of the longest lines while the lines kept their 300 pt width (probe and review sheet, 2026-12-05), and it made the snapshots depend on the test machine (review, 2026-12-04). The offscreen harness draws every scroll view as a trackpad shows it, for the same reason (ADR 0013 D436). Switched on a flag and animated, the top fade ran for 160 ms each time the panel opened on a long call, and the snapshots came out different from run to run (2026-12-04). A labelled Latest button in the controls' style, with the edges cut hard at the hairlines, read as a fourth control beside Pause and End and sliced the rows at both edges (variant sheets, 2026-12-04). With Reduce Motion the list scrolls at once and the new row and the button only fade. Every row is kept on the coordinator as it is stored (ADR 0017 D22), and the stack builds only the rows in view: opening the panel cost about 0.09 G instructions with 500 or 3,000 rows, a followed line about 32 M with 30 or 500 rows and 45 M with 3,000, and 200 wheel steps up 3.3 to 4.0 G with 3,000 rows. Run in turn with and without the scroll position, 200 steps took 3.2 to 3.4 G either way with 500 rows, so it adds nothing there; at 3,000 they took 1.9 to 3.4 G without it against 3.3 to 4.0 G with it, so a cost there is not ruled out (MeetingPanelBenchmark, 2026-12-07). What made them cost more than the first two rounds' 2.5 to 2.9 G, measured on the same base (2026-12-05), is unexplained. While the panel is open, a new line costs time linear in the call's length: the rows the panel holds are copied when one is added, the list diffs every row's identity, and the flagged set is rebuilt from every mark, so a followed line grew from 32 M to 45 M between 500 and 3,000 rows. Memory grows with the rows scrolled through, since the stack keeps a row once built: after scrolling back about 500 rows of 3,000, the process had grown by 2.5 to 36 MB from run to run (MeetingPanelBenchmark, 2026-12-05 and 2026-12-07). Latest is pressed in its end-to-end test, through Accessibility in the running app, twice, the second time with no new line since the last follow; that test opens no main window, so it runs with a full-screen app in front, since the panel joins the Space in front. It ends by closing the panel with a second click on the item, as a person does, and waits for the panel to give the keys back. Left open, the panel kept the keys it takes (D378), so the system named the E2E app its focused application, though the app never became active and the app in front never changed, and the check that an E2E app stays in the background failed at the test's end on GitHub's Mac, on main and on every pull request; every other meeting test ends with the panel closed (GitHub E2E runs and E2E probe, 2026-12-07). It scrolls a panel that takes the keyboard, so it runs only once the shared check finds the person away (ADR 0013 D342). The offscreen harness cannot press it: there the panel has no accessibility tree (ADR 0013), and clicks sent to a window that was never on screen never reached the button (probe, 2026-12-04). So the panel also takes a press from an environment count, latestPresses, that the app never sets and the offscreen tests raise.

A following list that a move with no marker leaves short of the bottom, moved up and not flush, is asked to the bottom again, even within the 6 pt slack. A move up of that kind is not the list's own scroll on its way down: rows measured shorter while a catch-up ran put the bottom above the list, the scroll view clamped the offset to 2 pt short of the new bottom, and the phase then stayed animating with no further report, so the list rested 2 to 3 pt short of the newest line, still following, until the next line came. That failed `MeetingLive.latestAndANewLineInOneTurnRestAtTheBottomAndFollow` in 3 of 28 runs on GitHub's Mac (traced on CI, run 48731427022, 2026-12-11), and most likely the same way in a release run on the maintainer's Mac at a load average of 6.6 (2026-12-10), which left no trace. `LinesFollowTests.aFollowingListThatAClampLeavesShortOfTheBottomGoesTheRestOfTheWay` replays that trace. A move down that stops short is still left alone, since the list's own scroll goes on to the bottom and re-asking each step restarts its animation.

The offscreen test that scrolled up 10 pt and back down 7 pt and expected the list to go the last 3 pt is gone; `LinesFollowTests.aScrollThatRestsJustShortOfTheBottomGoesTheRestOfTheWay` keeps the rule. In a real window, no rest a few points short of the bottom exists to test. Within a few points of the bottom the document is one height, and a few points above it, it is 14 to 30 pt taller. With the test's rows (`manyExcerpt(40)`), 10 pt up grew it 24 to 27 pt. With 40 rows of one line each it grew 14 pt. Coming back down shrank it again and clamped the list to the bottom. So the scroll back down rested 27 pt short or at the bottom, never 3. It failed in all 28 runs on GitHub's Mac, and in a release run on the maintainer's Mac 3.0 pt from where the bottom had been, while its own check that the list was 3 pt short passed against that old bottom. Three rewrites, measuring from the document after each step, building the rows above first, and even rows, failed in all 48 runs each (traced on CI, runs 48731427022, 48734301718, 48736340969 and 48743207791, 2026-12-11). Why the document grows as the list leaves the bottom is not known.

The panel's own scrolls, a catch-up and Latest's jump, no longer go through SwiftUI's scroll position. The pin inside the scroll view (`OverlayScroller.Pin`) moves the clip view itself, one step per display frame on the panel's settle curve, over 160 ms for a catch-up and 300 ms for Latest, or on the next frame with Reduce Motion. `LinesFollow` stays the one owner of following: after each of its answers, `OverlayScroller.Lander` arms the pin while it follows and disarms it when it does not, so the list follows from the moment the panel opens and again once the person scrolls back to the bottom, and a hold ends the pin's flight where it is. Armed with no flight, the pin lands the list again when the rows' document or the clip changes size, but only if the list was at the bottom before the change, so a move that sets no marker, such as VoiceOver's cursor or a Switch Control page, stays where it went and the follow rule decides on it. The pin never stops following on its own: it stays armed through such a move, and lands again once the list is back at the bottom, until `LinesFollow` says otherwise. Every mark the pin hears goes to `LinesFollow.heard(_:at:)` and is decided there. A wheel step up while the list follows stops following at once, before AppKit moves the list, and ends a flight where it is, so a catch-up never lands mid-scroll; a step down, a sideways tilt, or fingers resting on the trackpad without scrolling leave it following, and a line that comes meanwhile lands. A live scroll stops following as any marker does. The pin once kept its own block from a wheel event until the gesture or its momentum ended or the scroll view reported a rest, and a plain mouse wheel rolled down at the bottom, or tilted sideways, scrolled nothing, so none of those came: every catch-up after it was refused and the lines piled up below the edge with Latest hidden (review of PR #155, 2026-12-11). A wheel step up on lines shorter than the panel has nothing to scroll to and leaves them following. A gesture that a trackpad begins with no way, and that leaves the list no more than 2 pt above where it began (the wheel's jitter, `LinesFollow.jitter`), keeps a list that was following following when it ends, and catches up to the lines that came during it. AppKit's live scroll and SwiftUI's interacting phase both start with such a gesture and mark the person, so the list stops following, new lines grow below it, and when the gesture ended away from the bottom the list held there with Latest showing and the next line not followed. On GitHub's Mac with synthetic scroll events sent to the scroll view, a touch that begins (`began` with no delta, `changed` with no delta, or a 1 pt move) did that in 3 of 3 runs each, and a resting touch (`mayBegin` then `cancelled`) started neither a live scroll nor a phase and kept following (probe, 2026-12-11). Whether a real trackpad sends `began` for fingers that rest without scrolling, or only `mayBegin`, synthetic events cannot show; they go straight to the scroll view, not through the window and the app's event monitor, and carry no touches and no momentum. `LinesFollowTests` and `MeetingLive.aTouchThatLiftsWithoutScrollingKeepsTheNewestLineInView` keep the rule. While a flight runs, and until the first scroll report after its last step, the pin keeps a record of who moved the clip (`LinesMoves`): its own steps, a shift that comes in the same display frame as a size change of the document or the clip, which is the scroll view keeping its rows still as rows above are measured, or anyone else. `OverlayScroller.Lander.moved(from:to:by:in:)`, which the view calls on every scroll report, hands the first two to `LinesFollow` as the list's own move and the last as a move by nobody, so the rule that holds a following list on any unmarked move up while VoiceOver or Switch Control is on does not stop a flight on the scroll view's shift, and still stops it where VoiceOver's cursor left the list. A report reads the record of the moves since the last report, not whether a flight runs when the report comes, so SwiftUI reporting a flight's last step and a shift together after the flight ended still counts them as the list's. Reporting every unmarked move during a flight as the list's carried a VoiceOver user who pressed VO-Up during a catch-up back to the bottom, with the cursor's row off screen (review of PR #155, 2026-12-11). A VoiceOver move that makes the scroll view measure rows above in the same frame still reads as the list's. A flight ends when the pin leaves its window or its scroll view goes, and lands at once when its window is ordered out, as the panel is when it closes, or covered, so no display link is left firing for a closed panel and it opens again at the newest line. During a flight the pin carries on from wherever the clip is, its target moving with the bottom while its deadline stays: when rows above the view are measured, the scroll view shifts the clip to keep its rows still, and a flight that treated a 1 pt shift as someone else's move and dropped it left Latest 37 pt short in 1 of 30 runs (probe, 2026-12-11). A flight that ends above the bottom lands again. With the scroll position, Latest from the top of a long call rested short of the newest line in 3 of 30 runs of the six follow tests in one process, and in 19 of 48 runs with every core busy; with the pin, in none of 30 and none of 48, with the gap under the newest line and without it, the Reduce Motion cases included (probe on GitHub's Mac, 2026-12-11). A probe that logged the scroll view's own heights beside SwiftUI's showed why, in each of the 15 short rests it traced, 28 to 48 pt short: SwiftUI's geometry gave the rows' new height before AppKit's document view had it, the request was placed against the shorter document and clamped to its old bottom, and when the document then grew, SwiftUI reported nothing, since it had already given that height, so nothing asked again. Asking again did not help either: the position read inside the scroll callbacks was at times older than the last one set, so a new request repeated a value the scroll view had already taken and was dropped, and the position was set back to the request before the last. Only SwiftUI writes that value, since the panel's own writes were each logged and none set it; that is read from the order of the log, not from SwiftUI's code. So the size change of the document view is what says the rows are measured, and it is what moves the list. The pin moves the clip only on a display frame, never inside a notification or a SwiftUI callback: moved inside the document's frame-change notification, which SwiftUI posts during its own layout, the move was later undone, as SwiftUI's offset still lagged it and the clip went back to that offset with no size change and no report, and Latest under Reduce Motion on the 3,000-row call rested 268 pt short in 78 of 78 runs without the gap under the newest line. The gap had hidden it by changing the timing; it stays only as the lines' own spacing. The frames come from the screen's display link, so they run in an offscreen window too, and with no screen one task lands the list at once. Where this record says earlier which target a scroll asks for (a point, never the bottom edge; the end row by identity for Latest; a position not reset before a repeat) and that SwiftUI puts a request back after a scroller set, it describes the scroll position, which the panel no longer sets. `LinesScrollerTests` keeps each rule: a landing that rows outgrow, a move with no marker and the list it brings back to the bottom, a wheel rolled down at the bottom, a sideways tilt, a touch that lifts without scrolling, a live scroll, a hold, a reopened panel, a scroll back to the bottom, a hold with following off and with it on, a wheel step up and a live scroll mid-flight, a resize mid-flight, a shift mid-flight, a flight whose lines leave the window, a flight whose panel is ordered out, an unmarked move up and a shift with a resize during a flight with an assistive tool on, a report that comes after a flight's last step, and Reduce Motion turned on mid-flight. `LinesFollowTests` keeps the wheel rules and the shift during a flight with an assistive tool on.

### D385. A drop card takes clicks, never the keys, and waits while the pointer is on it

Where: `Sources/Awaaz/MenuBar/DropCard.swift` (CardWindow, DropCard, DropCard.Host), `Sources/Awaaz/MenuBar/MeetingWindow.swift` (MeetingWindow.Reach, MeetingWindow.trackPointer(), MeetingWindow.rest), `Sources/Awaaz/MenuBar/WindowMotion.swift` (WindowMotion, WindowMotion.Curve), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.timing(_:)), `Sources/Awaaz/MenuBar/CardHold.swift` (CardHold), `Tests/AwaazTests/SavedCardTests.swift` (CardHoldTests, DropCardTests, MeetingWindowReachTests, WindowMotionTests), `Tests/AwaazUITests/DropMotionStrips.swift` (DropMotionStrips), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.realClicksOnTheSavedCardLeaveTheFocusWhereItWas, MeetingLive.theSavedCardLeavesAfterEightSecondsButNotWhileThePointerIsOnIt)

A card that drops from the item on its own, such as the Saved card, comes while the person is typing in another app, so it must never take the keys: its window cannot become key, it is ordered front without activating the app, and its hosting view accepts the first click, so Open works on the first click while the app in front keeps its focus and its field. It hangs where the panel does (D380) and moves as the panel does (D377). A place that changes while it drops turns the drop toward it over the time left in the drop, so a burst of changes cannot stretch it, on `Brand.Meeting.turn`, a curve that starts gentler than the drop's: on the drop's own curve the sideways move covered half its distance in the first 20 ms (design review of the motion strips, 2026-12-05); and a lift that starts during a drop is never snapped back by the drop ending; `WindowMotion` holds that state, so it is tested without a window. When the card moves to follow the item, it reads the pointer again, since a window moving under a still pointer sends no enter or exit; when the item moves to another screen, the card lifts instead of sliding across. A card shown while one is up replaces it at once and the item stays lit; one still lifting is taken away. Its content is any view, drawn on the meeting surface (D381), so the ask card can use the same panel and motion; the window sits behind `CardWindow`, which a fake stands in for in the tests. It leaves on its own after its hold, which is one sleep on the injected clock: the pointer entering the card cancels the sleep and keeps what is left, and leaving it sleeps for the rest, as a notice does (D356); a card shown under the pointer waits for it to go. While a card hangs under the item, the item is highlighted, as it is while a menu hangs from it; a card at the screen's top right lights nothing.

### D386. The Saved card shows when a meeting is ready and leaves after 8 s

Where: `Sources/Awaaz/MenuBar/SavedCards.swift` (SavedCards), `Sources/Awaaz/MenuBar/SavedCard.swift` (SavedCard), `Sources/Awaaz/Meetings/SavedMeeting.swift` (SavedMeeting), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.saved, MeetingCoordinator.saved(_:in:)), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.wireSaved(), AwaazStatusItem.hang(size:keepingRightEdge:), AwaazStatusItem.spot), `Sources/Awaaz/MenuBar/DropCard.swift` (DropCard.ItemSpot), `Sources/Awaaz/MenuBar/CardAnchor.swift` (CardAnchor), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.cardWidth, Brand.Meeting.savedHold), `Tests/AwaazTests/SavedCardTests.swift` (SavedCardTests, SavedCardsTests, CardAnchorTests, DropCardTests.theItemIsWatchedOnlyWhileACardIsUp()), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.theSavedCardOpensTheMeetingAndNeverTakesTheKeys, MeetingLive.clickingTheItemLiftsTheSavedCardAndRecordingAgainKeepsItGone)

When a meeting ends and the store reads it back as ready, after its voices are sorted when they are, the item drops a 336 pt card: a check, "Saved", the length, then the marks only when there are some, with Open. The numbers come from the store, not from what the coordinator counted, so the card says what was kept. A meeting that is not ready, because the app quit while sorting or its end or sorting was not stored, shows nothing. The length counts whole minutes, so under 60 s reads "Under a minute" and 59 min 59 s reads "59 min"; the card spells it out ("1 h 12 min") where the item's capsule keeps its compact "42m", as the v3 design draws both. `stop()` reads the meeting back from the store once more, off the main actor, before it sets the phase to idle rather than after, so the card and the idle item arrive in one main-actor step; the cost is that the recording capsule stays for the few milliseconds the read takes. The coordinator says the meeting is saved in the same step that sets it idle, before the item's observation has turned it back into the plain icon, so the item applies its plain look first and the card is placed against where the item will settle. Applying the plain look shrinks the item's window in place, keeping its left edge, and a few milliseconds later the menu bar moves it back to its right edge, since items are laid out from the right; so the card is placed under the shrunk item moved to the right edge it had before, which is where it lands. Placed against the item as it was just after the shrink, the card was placed 37 pt left and turned back while dropping, which the E2E test read mid-turn as 14 pt off centre (E2E, 2026-12-07, button 1062 to 1128 then 1099 to 1165). The card still follows the item: when the item's window moves or resizes, the card is placed again and its drop turns toward the new place instead of jumping there when it lands. `CardAnchor` listens to every window's moves only while a card is up, adding the observers when a card shows and removing them when it lifts or vanishes, and keeps those of the item's window as it is then, so a window the item gets later, after Show in menu bar is turned off and on, is followed too. Placed once against the recording capsule, it hung 37 pt off centre once the item shrank (review and E2E, 2026-12-04). When the item is hidden, by Show in menu bar off or a full-screen Space, the card hangs at the screen's top right (D380). VoiceOver hears "Meeting saved", the length, the marks and that it is first on the Meetings page, since the card itself leaves after 8 s. Open lifts the card and opens the meeting on the Meetings page (D369). The card leaves after 8 s, long enough to read four words and reach Open, and waits while the pointer is on it (D385). A new recording lifts it, and so does a click on the item: once the call is over the item has its menu again, which hangs at the same level and would open over the card, so the menu opening lifts it, which is also how to send it away early. While the menu tracks, the card leaving does not clear the item's highlight, which the menu owns.

### D387. The ask card drops from the item when a call starts, and goes as Not now after 15 s

Where: `Sources/Awaaz/MenuBar/AskCard.swift` (AskCard, AskCard.Ask, CallCard), `Sources/Awaaz/MenuBar/AskCards.swift` (AskCards, AskCards.ask(for:), AskCards.answered(_:_:), AskCards.menuOpens(), AskCards.menuCloses(), AskCards.showWaiting()), `Sources/Awaaz/Meetings/CallWatcher.swift` (CallWatcher.mayAsk), `Sources/Awaaz/MenuBar/CardAnchor.swift` (CardAnchor.menuCloses), `Sources/Awaaz/MenuBar/DropCard.swift` (DropCard.show(_:for:gone:)), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.wireSaved()), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.askWidth, Brand.Meeting.askHold), `Tests/AwaazTests/AskCardTests.swift` (AskCardTests), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (OffscreenUI.MeetingLive.askCard(), OffscreenUI.MeetingLive.asks), `Tests/AwaazUITests/AskCardLayoutTests.swift` (OffscreenUI.AskCardLayout), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (E2E.MeetingLive.theAskCardKeepsTheCallAndNeverTakesTheKeys())

When the call watch asks about a call (ADR 0017 D34), the item drops a 372 pt card in the Saved card's place and motion (D385): the call's icon, "Keep this Zoom call as text?", one line that says what is kept and what Keep does next ("Text only, no audio. Later Zoom calls are kept too."), then Keep and a close button, as ADR 0017 D56 chose. When the person's calendar names the call (ADR 0017 D54), the title reads "Keep Design review as text?". A browser call with no call service, whose Keep keeps only that call (ADR 0017 D35), reads only "Text only, no audio.". The title wraps to two lines and the line under it to three before either shortens, so the promise is never cut for a long app name. A call its rule keeps shows the keeping notice (ADR 0017 D56) in the same card and motion, with Stop in Keep's place. The card is the same drop card as the Saved card, one card at a time: a Saved card that comes while an ask shows replaces it, and an ask replaces a Saved card. Every way the card leaves without an answer counts as Not now: its 15 s hold running out (paused while the pointer is on it, D385), the menu opening, another card taking its place, or nowhere to hang it. An ask the watch takes back, because a meeting started or its rule became Never, lifts the card and answers nothing. The card takes clicks but never the keys, so a call app in front keeps its focus. VoiceOver hears the question as an announcement. An ask that comes while the Saved card shows waits for that card to go, through the shared card's freed hook, so the person sees both; opening the menu while it waits ends it as Not now, as it would end a showing ask. An ask that comes while the menu is open, such as the next call waiting once the menu's opening answered the ask showing as Not now (ADR 0017 D34), waits for the menu to close, so a card never drops beside the open menu (review of PR #130, 2026-12-09). It shows one turn of the main actor after the menu closes, as AppKit can end the menu's tracking before it runs the item chosen, and only if the watch still asks about it and no meeting is starting or running: Record chosen from that menu sets the meeting starting in that turn, so the ask waiting never flashes up, nor is announced, before the watch takes it back. A waiting ask the watch takes back is forgotten at once, so opening the menu later never answers it.

The close button is a quiet 20 pt circle with a cross right of Keep, so the one filled button is the answer and the cross reads as going away; VoiceOver reads it as Not now. Until ADR 0017 D56 the card also held an Always checkbox and a Never ask button; both moved out of the moment a call starts. Where each control sits is checked from geometry in every case the card and the notice are drawn in (ADR 0013 D285), so a long app or event name that shortens never pushes Keep, the close button or Stop out of the card or over each other.

### D388. Settings has a Meetings tab that lists each call rule with Ask, Always and Never

Where: `Sources/Awaaz/Pages/Settings/SettingsMeetingsSection.swift` (SettingsMeetingsSection), `Sources/Awaaz/Pages/Settings/SettingsTab.swift` (SettingsTab.meetings), `Sources/Awaaz/Pages/Settings/SettingsPage.swift` (SettingsTabBar), `Tests/AwaazUITests/FeatureTests.swift` (FeatureTests.eachCallRuleCanBeSetBackToAskOrNever()), `Tests/AwaazUITests/SettingsSnapshotTests.swift` (SettingsSnapshots.meetingsCallRules())

Once the ask card can write Always (ADR 0017 D40), the person needs a place to take it back. The Meetings tab, between Dictionary and History, holds the calendar's card (ADR 0017 D62) and under it one card in the Never mute list's pattern (ADR 0003 D2): a Calls row that says what the rules do, with Add App, then a row per rule with the app's icon, its name, a note for a service ("In any browser") or an app no longer installed ("Not on this Mac"), and a segmented Ask, Always, Never, so every rule shows at a glance and changes in one click. A browser's own row, kept for its calls with no call service, offers only Ask and Never and shows a saved Always as Ask (ADR 0017 D41). A menu per row would hide the rule behind a click. A change writes `Settings.callRules` at once, and the call watch applies it to a showing ask (ADR 0017 D39). A browser service has no app icon, so its row shows a globe. Seven tab titles at the 20 pt gap overflow the tab bar at the window's minimum width and the system cut Microphone, Dictionary and Meetings to an ellipsis, so the bar falls back to a 12 pt gap when the wide one does not fit.

### D396. A call awaaz cannot hear is a row under the panel's header and two items in the menu

Where: `Sources/Awaaz/MenuBar/MeetingPanelContent.swift` (MeetingPanelContent.unheard, UnheardRowStyle), `Sources/Awaaz/MenuBar/MeetingPanelLines.swift` (MeetingPanelLines.shorter), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.unheardHeight, Brand.Meeting.unheardSection), `Sources/Awaaz/MenuBar/MeetingMenu.swift` (MeetingMenu.unheardLine, MeetingMenu.audioSettingsTitle), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (MeetingLive.theUnheardRowKeepsThePanelsHeight), `Tests/AwaazUITests/FeatureTests.swift` (Features.aCallAwaazCannotHearShowsInTheMenuAndPanelAndOpensItsSetting), `Tests/AwaazTests/LinesFollowTests.swift` (LinesFollowTests.aShorterViewWhileFollowingStillEndsAtTheNewestLine)

The panel shows it first under the header, in its own section between hairlines, so it is read before the lines it explains: a filled muted speaker glyph in the header's icon column and weight, "Awaaz can't hear the call." in the lines' ink and "Turn on System Audio Recording" with an arrow out right after it, both in secondary ink so they read as one link. The whole row is one button: a soft fill under the pointer and a darker one with a 0.98 press (no scale with Reduce Motion), as the design review asked, since at rest it looked like a section and not a control (2026-12-04). No red or orange: orange is the You track and the system's microphone dot, and red would read as recording failing, while the recording of your side goes on. In the menu, a line under "Recording ... call" says the same and a "Turn On System Audio Recording..." item opens the setting, above Stop Recording. The panel keeps one height (D378), since its window is sized once when it opens (D380) and a row arriving while it is open would otherwise push the controls out of it: the row is 34 pt tall and the lines' scroll view gives up exactly the row's section, hairline, gaps and all, so about two lines stay in view and the controls never move. While the lines follow the call (D384), a view made shorter counts as the list growing, so it still ends at the newest line; when the row leaves, the taller view is at the bottom and keeps following. Neither moves: the row appears and leaves with the state, as the panel's other text does.

### D389. A notice shows a turn after the pill goes idle

Where: `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.phaseChanged), `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.showWhenFree), `Tests/AwaazTests/TakeCoordinatorLearningTests.swift` (TakeCoordinatorLearningTests.theNoticeShowsAfterThePillsWindowHides(), TakeCoordinatorLearningTests.aPhaseSetRightAfterIdleLeavesTheNoticeWaiting())

Going idle calls `wentIdle` last, after everything else the phase change does. Its listener, the fix notice queue, looks one main-actor turn later, never inside the call, and so do its other wakes (a notice queued, a take ending, a take starting over a notice; ADR 0009 D31). The pill's window acts on a phase change a turn after it (D267), so it sees the idle phase and starts its hide, or a Pasted card's flight, and then shows the notice with its show animation (D268), as it did when the queue looked on a 100 ms tick. Shown inside the idle change, the notice was all the window saw: it skipped both its hide and its show, so a Pasted card that timed out turned into the notice in place, and two notices from one message replaced each other without a hide. The tick let the hide run for up to 100 ms first; the turn lets it start, then the show takes over at once. A phase set straight after idle, in the same turn, as the preview demo does, leaves a waiting notice queued, since the pill is no longer idle when the queue looks; the notice shows at the next idle.

### D397. On a Meet call the panel names each line in a fixed column and lists who is on the call

Where: `Sources/Awaaz/MenuBar/MeetingPanelRow.swift` (MeetingPanelRow.speaker(_:)), `Sources/Awaaz/MenuBar/MeetingPanelContent.swift` (MeetingPanelContent.people, MeetingPanelPeople), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.rehang(_:)), `Sources/Awaaz/MenuBar/ShortNames.swift` (ShortNames), `Sources/Awaaz/Brand/Brand+Meeting.swift` (Brand.Meeting.speakerWidth, Brand.Meeting.peopleShown), `Tests/AwaazTests/ShortNamesTests.swift` (ShortNamesTests), `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (MeetingLive.panelWithMeetNames, MeetingLive.aNameArrivingChangesOnlyTheName)

A call line on a Meet call shows the name Meet marked speaking over it (ADR 0017 D45), or Them until it has one; the person's own lines stay You. The name sits in the same left column as You and Them, widened from 40 pt to 62 pt, one line, cut with an ellipsis at its end, or in its middle when it carries an initial or the whole name, so two people who share a first name stay told apart when cut, so a name that arrives or changes after the line shows changes only that text: no line grows, nothing below moves, and a person reading further up keeps their place. The column fits Speaker 10 at the label's size for the voices of a call outside Meet. Two other layouts were drawn and set aside: the name on its own line above each line, which costs a row of height per line in a 120 pt window, and the name run into the start of the line, which rewraps the line when a longer name replaces a shorter one. Each person shows by first name, with the last name's initial when another person on the call shares the first name, and the whole name when that is shared too (cut to the column); the full name is what VoiceOver reads and what the saved meeting keeps. A named line is drawn in the secondary ink, Them stays in the tertiary ink, and You keeps its colour.

Under the header, a line lists who Meet shows on the call, the person's own You left out: as many first names as fit on one line, up to eight, then how many more ("With Odile, Tamsin and 6 others"), so a call of sixty never wraps; when not even one name fits beside the count, the name is cut and the count kept. The names are in name order, not Meet's. It appears when the first roster arrives, which grows the panel once, near the call's start: an open panel hangs again at its new height (D380) rather than clip its header and controls, and shrinks back if the line goes; a call outside Meet has no such line and keeps its height.

### D390. Pill widens before it grows taller

Where: `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Motion.Growth, Brand.Motion.panelOpen, Brand.Motion.panelClose), `Sources/Awaaz/Preview/PreviewView.swift` (PanelLength), `Sources/Awaaz/Preview/PreviewRoot.swift` (Transaction.panelGrowth), `Tests/AwaazTests/PanelGrowthTests.swift` (PanelGrowthTests.reduceMotionTablePicksReducedGrow(opening:)), `Tests/AwaazUITests/MotionStripTests.swift` (MotionStrips.thePillWidensBeforeItGrowsTaller())

When the pill becomes the card its width moves on a 0.23 s spring and its height on panelGrow (0.28 s); back to the pill, both wait 60 ms for the words to leave (D395), then the width moves on a 0.20 s spring and the height on a 0.24 s one, both held in Motion.CardClose. The close height is its own spring, not panelHide: panelHide hides the whole panel (D67) and the two can be tuned apart. All are critically damped, so the shape leads with its width and never overshoots: measured offscreen 107 ms in, the width was 77% of the way and the height 68%. Each side is its own animatable frame, PanelLength, which takes its animation from a transaction value set only when the pill and card swap, so a height change as lines are added keeps panelGrow (D68). A scoped transaction around a plain frame did not change how the clipped surface moved, even forced to a 1 s linear curve, so each side interpolates its own length. The corner radius stays fixed (D90). Under Reduce Motion both sides take Reduced.panelGrow. PanelGrowthTests.reduceMotionTablePicksReducedGrow is a table check only: it reads which animations Growth.panel picks under Reduce Motion and does not watch a side move. The width leading on screen is checked by the offscreen motion test thePillWidensBeforeItGrowsTaller, which draws PreviewView at five moments of the opening, each animation pinned to that moment, so it sees the same frames on any machine and runs on GitHub's runner with the rest of AwaazUITests (ADR 0013 D443).

### D391. Words leave before the card flies

Where: `Sources/Awaaz/Preview/DispatchFrame.swift` (DispatchFrame.at), `Sources/Awaaz/Brand/Brand.swift` (Brand.Motion.contentOut, Brand.Timing.dispatchLead)

When the card flies to the insertion point (D76), its words and check fade first, on a critically damped 0.09 s spring, and the card waits 70 ms, by when they are under 5%, before it shrinks and fades over Timing.dispatch; by the time the card is 5% smaller they are under 2%. Shrinking with the words in it drew a smudge of tiny text on the way out, and a 40 ms wait with a 0.16 s spring still left them readable at a quarter strength in a card 85% of its size. The empty card still flies, so it still shows where the words went. The frame is worked out from the elapsed time on each display frame of the dispatch, and nothing runs outside one.

### D392. Inserted holds 350 ms when the card flies

Where: `Sources/Awaaz/Brand/Brand.swift` (Brand.Timing.dispatchHold), `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.hold(dispatching:)), `Sources/Awaaz/Preview/PreviewModel.swift` (PreviewModel.reduceMotion)

Inserted holds 350 ms instead of insertedHold's 420 when the card will fly to the insertion point. The check comes in on the row swap (D69), 60 ms late and on a spring, so it reads solid (above 0.9) from about 196 ms; holding 350 ms and then letting the words leave first (D391) keeps it solid for about 160 ms, and the words are unreadable (under 30%) about 385 ms after Inserted instead of about 590; the empty card is gone at 660 ms, as before. A 160 ms hold was tried and dropped: the check never passed 0.8 before it left. insertedHold stays where nothing flies: an outcome shown alone, a field that reported no position, Reduce Motion, where the card fades on Reduced.dispatch, and the fix mark (D121), which shares it. The model reads Reduce Motion the way the panel does, so the shorter hold comes only with the flight.

### D393. Card rows arrive without a stagger

Where: `Sources/Awaaz/Preview/PreviewView.swift` (PreviewView.content)

The card's growth is its entrance: what arrives in it does not stagger or come in from a scale or a blur. The written words already arrive word by word (D73) and the microphone hint waits for the card to have room (D11), and the only other row is the caption row, which was the pill. The pill opens from the dictation key many times a day, where a stagger would slow every take.

### D394. No Starting caption

Where: `Sources/Awaaz/Preview/PreviewPhase.swift` (PreviewPhase.caption)

The pill says Listening from the moment it shows, with no Starting caption for a slow start, because Listening is true from the press: the microphone stays ready between takes (ADR 0003 D8) and a ready one keeps the audio from before the press (ADR 0003 D156), a Bluetooth start is covered by the Mac's microphone (ADR 0003 D1), and a closed one opens in about 70 ms (ADR 0003 D12), inside the 150 ms the pill waits before it shows (D83). A Starting caption would tell people to wait when nothing they say is lost.

### D395. Words wait for room and leave first

Where: `Sources/Awaaz/Preview/PreviewView.swift` (PreviewView.content), `Sources/Awaaz/Brand/Brand+App.swift` (Brand.Motion.Growth.words, Brand.Motion.CardClose), `Tests/AwaazTests/PanelGrowthTests.swift` (PanelGrowthTests.theWordsAreGoneBeforeAnEdgeReachesThem())

The written words show only while the panel is the card. When the pill grows into the card they fade in on Motion.fade after 100 ms, once the card is about two thirds of the way taller, so the rising top edge never cuts through the first line. Without that the first line showed cut by the card's top edge for about 30 ms on every take.

When the card goes back to the pill, at Undo or at a new take during the Inserted hold, the words fade at once on Motion.contentOut and every edge that can cut them waits 60 ms (Motion.CardClose.wait) before it moves. Three edges can: the card's right edge, the card's top edge, and the top of the text block itself, which shrinks as the text is cleared. The text block takes the card's height animation from the same transaction value, so it waits too. Worked out from the springs for a two-line transcript: the words are under 10% at 56 ms and at 7.9% when the edges start; the right edge reaches a full line at about 69 ms with the words at 4.6%, and the card's top edge reaches the first line at about 95 ms with them at 1%. Starting together, the right edge reached a full line about 9 ms in with the words still at 86%, and the text block's top, falling at once on panelGrow, was 7 pt into the first line at 33 ms with the words at 33%. The wait makes the close settle about 60 ms later, the height at about 314 ms instead of 254; a longer wait would only hold an empty card. Motion.CardClose owns the close: each of the width, the height and the words is a Move, a spring and the delay before it starts, and the same Move gives both the animation that ships and the progress at a time after the close starts, the way SwiftUI runs a spring after a delay. CardClose builds the close Growth from its three Moves and panelClose is that Growth, so slowing the words, dropping the wait or changing a spring changes what PanelGrowthTests.theWordsAreGoneBeforeAnEdgeReachesThem samples. That test first checks that Growth.panel picks CardClose's Growth for a close with motion on, then samples every millisecond with the narrowest pill and fails if an edge still moving inside the text's bounds meets words at 10% or more; it fails with the old simultaneous start from the first millisecond. It checks the timing, not the view. The wiring in PreviewView.content that applies it is checked by no test CI runs: the unscoped transaction that gives the text block the card's height animation, the scoped transaction that gives the words' opacity the words animation, and PanelLength taking each side's animation. Deleting any of them leaves CI green. The only offscreen strip, thePillWidensBeforeItGrowsTaller in AwaazUITests, watches the grow, not the close, so on the close that wiring is checked only by watching the app.

The opacity and the text block take their animation from the same transaction value as the card's sides, so a line added while the card is open does not fade or wait. Under Reduce Motion the words and both sides ease together with Reduced.panelGrow, with no wait.

### D398. The Meetings page starts and stops a meeting from its header

Where: `Sources/Awaaz/Meetings/MeetingStartControl.swift` (MeetingStartControl), `Sources/Awaaz/Meetings/MeetingStartButton.swift` (MeetingStartButton), `Sources/Awaaz/Meetings/MeetingsListView.swift` (MeetingsListView.withStart(subtitle:)), `Sources/Awaaz/Window/PageHeader.swift` (PageHeader, TitleFirst), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.Failed), `Sources/Awaaz/Meetings/MeetingsEmptyView.swift` (MeetingsEmptyView.body), `Sources/Awaaz/Brand/Brand.swift` (Brand.Symbol.record, Brand.Symbol.stopRecording), `Sources/Awaaz/E2E/MeetingFixture.swift` (MeetingFixture.frontParts, MeetingFixture.Refused), `Tests/AwaazTests/MeetingStartControlTests.swift` (MeetingStartControlTests), `Tests/AwaazTests/PageHeaderTests.swift` (PageHeaderTests), `Tests/AwaazE2ETests/MeetingLiveTests.swift` (MeetingLive.aMeetingStartsAndStopsFromTheMeetingsPage, MeetingLive.theNarrowestPageKeepsALongAppNameAndAFailedStartInside, MeetingLive.theNarrowestPageKeepsTheTitleWholeBesideAWideAppName, MeetingLive.aFailedStartSaysWhyUnderTheStartThatFailed), `Tests/AwaazE2ETests/VisualTests.swift` (VisualChecks.primaryControls(of:))

The Meetings page listed past meetings and offered no way to record one, so a person who opened it on a call had to find the menu bar item. Its header now holds the start in PageHeader's actions slot, where Granola, Otter and Notion's meeting notes keep theirs, top right of the list. While nothing records it offers what the menu offers (ADR 0017 D50), through the same AppState.record calls and under the menu's titles: the call Awaaz found is the main button, the one in the app last in front when there are several, else the first, and beside it is the start by hand, Record Meeting in <App> or Record Meeting, All Sound, unless it would record the found call's app. With no call found the start by hand is the main button. The found call is the main one because the call watch saw it on the microphone, which says more than which app was in front; the start by hand stays beside it because detection can miss a call or be wrong about one. Under the buttons a line says what the main one records, such as Records Ember and your microphone, or Records all sound on this Mac and your microphone, and every start's help tag and VoiceOver hint say what that start records, with the app's full name, so the person knows what a press records before they press. Pressed, the main button reads Starting... and cannot be pressed, then Stop Recording with the line Recording Ember call and the minutes so far; Stop Recording ends the meeting as the menu's Stop does, and while the meeting finishes it reads Finishing... and cannot be pressed. The live panel is not opened: a found call does not open it either, it would take the keys from the app the call is in, and the menu bar item turns into the recording capsule that opens it. The empty page's words point at the button as well as the menu bar.

A start that failed says why under its own button in the danger color, and the line under the buttons stays, so the person still reads what a press records next to why the last one did not start; a microphone refusal adds Turn On Microphone Access... under the reason (ADR 0017 D52). The reason first sat under the line, which says what the found call records, so a failed start by hand beside a found call read as the found call failing (review, 2026-12-09); the coordinator now keeps which start failed with its reason, and the page matches it by kind of start: a found call's reason sits under the found call and a start by hand's under the start by hand. It does not match the exact start, because the start by hand follows the app in front: Turn On Microphone Access... brings System Settings to the front, the start by hand becomes Record Meeting, All Sound, and an exact match moved its reason under the found call (review, 2026-12-09). When no button of that kind is shown, such as a found call that has gone, the reason goes under the main button. Before this record the reason replaced the line.

The header is a PageHeader, laid out by TitleFirst, as every page header is: the title keeps the width it takes on one line, the actions get what is left, and the title is measured at the width it is placed at, so a title or subtitle that wraps makes the header taller. TitleFirst first measured the title on one line and then placed it narrower, so a title that wrapped grew up past the header's top: at 760 pt Today's headline, built to wrap, lost its first line under the top of the page (review, 2026-12-09). Two starts side by side take about 330 to 390 pt with real call app names, Record Meeting, All Sound beside Record Microsoft Teams Call for one, and the narrowest window (760 pt, D24) leaves about 350 pt beside the title. So the header is offered both ways through ViewThatFits: side by side when that fits whole, else the start by hand above the main button, every row right-aligned. The title keeps its own width and the actions get what is left (TitleFirst, for every page header); when that is less than they need, the button titles are cut at the end and the line in the middle, so it still ends with and your microphone, while each start's help tag, VoiceOver label and hint keep the whole name. A cut by character count, at 24, was tried first and dropped: 24 wide letters or CJK characters still need about 430 to 480 pt, so a name under the count pushed the title down to a sliver, since the actions never shrank (review, 2026-12-09).

Three other places were weighed. A row pinned above the list scrolls with it in some layouts and reads as one more meeting; an icon in the window's toolbar has no room to say what it records; a split button with the start by hand in its menu keeps one width but costs a second click and looks unlike the page's other buttons. MeetingStartControlTests checks what the control shows and does in each phase, the start by hand beside a found call and when it is left out, the line kept under a failure, each reason under the start of its kind, and the whole name in every title, line, hint and accessibility label. Four E2E tests use the page. One presses the start, sees Stop Recording and the line change, stops from the page and finds the call in the export. One opens the page at its narrowest with a made-up 33-character app in front and a refused microphone, presses the found call, and checks that the starts, the line, the reason and the settings button sit inside the window without overlapping each other or the title. One opens it at its narrowest with no call found and a made-up 24-letter wide name in front, and checks the title keeps the width and height it has at 980 pt. One presses the start by hand beside a found call with the microphone refused and checks the reason sits under the start by hand, not under the found call. The first three leave screenshots that are not compared with references. PageHeaderTests checks that a title and a subtitle that wrap make the header tall enough to hold them; it is the guard, since it fails on the old one-line measure (run 48437603816). An E2E test opens Today at 760 pt with a made-up top app long enough to wrap the headline twice and leaves a screenshot of it; it does not guard the cut, because Accessibility reported the cut headline inside the window and the test passed on the old code (run 48437599456). The page's layout checks at every size now include the start and its line, and the Apps and Privacy subtitles. The meetings and meetings-empty window snapshots in AwaazUITests change with the header and need re-recording on the maintainer's Mac.

### D399. A page title sits at the top of its header in every state

Where: `Sources/Awaaz/Window/PageHeader.swift` (TitleFirst.frames(in:title:actions:)), `Tests/AwaazTests/PageHeaderTests.swift` (PageHeaderTests)

TitleFirst (D398) put the title block and the actions on the header's bottom edge. On every page but Meetings the title block is the taller of the two, so it fills the header and the actions sit on its last line. The Meetings start is a button with a line under it: with meetings the page count under the title made the two about the same height, but an empty page has no count, so Meetings dropped about 20 pt and sat beside the line instead of the button, and the title moved when the first meeting arrived. The title now sits on the header's top edge and the actions stay on its bottom edge. Where the title block is taller nothing moves, since it still fills the header; where the actions are taller the title's top meets the button's top and the line hangs below, so a title reads in the same place on every page and in every state. Top-aligning the actions too was weighed and dropped: it would lift Apps' Add an app off its subtitle's line. PageHeaderTests checks both cases on the placement, which is a pure function so it can be checked without drawing. The meetings-empty window snapshot in AwaazUITests changes and needs re-recording on the maintainer's Mac.

### D400. Outside Meet the panel names a call line Speaker N as soon as the voices are told apart

Where: `Sources/Awaaz/MenuBar/MeetingPanelRow.swift` (MeetingPanelRow.speaker(of:on:names:)), `Sources/Awaaz/Meetings/MeetingExcerpt.swift` (MeetingExcerpt.Row.voice), `Tests/AwaazTests/MeetingLiveSpeakersTests.swift`

D378 said voices are told apart only after the call. Now a call line reads Speaker 1, Speaker 2 and so on from the running sort of the call's voices (ADR 0016 D25), in the same fixed column D397 widened to fit Speaker 10, so a label that arrives or changes changes only that text and the 120 pt lines area (D384) keeps its height. A name Meet marked speaking over the line (ADR 0017 D45) reads before it, since Meet's marks come from the call itself; Them stays for a line no window has labelled yet, in the tertiary ink, and a Speaker N line is drawn in the secondary ink as a named one is. VoiceOver reads the same Speaker N. The saved meeting numbers its speakers by the end sort (ADR 0016 D15), which reads the same numbers whenever the two sorts agree on who said the early lines.

### D401. The pill's sides are whole points, so no edge steps back as it widens

Where: `Sources/Awaaz/Preview/PreviewView.swift` (PanelLength.body(content:), PreviewView.panelHeight), `Sources/Awaaz/Preview/PreviewPanel.swift` (PreviewPanel.present()), `Tests/AwaazUITests/PillEdgeTests.swift` (OffscreenUI.PillEdges.theEdgesOnlyMoveOutward(_:)), `Tests/AwaazUITests/Harness/Offscreen.swift` (Offscreen.draw(_:scale:))

The pill sits centered in its panel, and while it listens it widens one point each time the trace takes a sample (LevelHistory.pillSlotWidth), on Motion.trace, an 80 ms linear curve. Since D390 each side is the animatable PanelLength, so every frame lays the pill out again at the width the animation has reached, which is a fraction of a point. The layout puts the centered pill's left edge on a device pixel, but the shape is drawn at the fractional width from there, so when the left edge snaps out by a pixel the right edge, which is that origin plus the width, snaps in with it. A recording of the dictation pill at 2x showed the right edge going 354, 356, 354, 355 while the left went 169, 169, 168, 167, and the pill's center swinging between three positions half a pixel apart as it grew: a jitter from the first sample on. The plain frame before D390 was moved by SwiftUI's own geometry animation, which does not lay the view out at each in-between width, so it never showed it.

PanelLength now lays the pill out at its animated length rounded to a whole point, on both sides. A centered whole-point width puts the left edge on a half point, a device pixel at 2x, so at 2x both edges move out one pixel at a time, together, and the center never moves; at 1x they take turns. Either way the far edge is the snapped origin plus a whole number of pixels, and when the width grows by n pixels the origin moves back at most n, so neither edge can step inward. The length the animation hands over only grows while the pill grows, and rounding keeps that order, so the rule holds for any curve, the trace's 80 ms linear one and the card's springs alike. The ends of every animation are whole points already, so rounding never moves where it lands: the pill width was rounded up already, the card width is now rounded down to a whole point from the screen's visible width, and the card height is rounded up, which leaves at most a point more room above the text.

Rounding only the left edge, or holding an edge where it was, would be a clamp on one value with the next curve free to break it again; drawing the shape at the snapped width instead would still leave the width interpolating on its own. A whole-point length is the one rule both edges follow from, and it is in PanelLength, the one place the pill's sides are sized.

theEdgesOnlyMoveOutward draws the pill, placed as PreviewRoot places PreviewView, at 81 lengths 0.1 pt apart, which is the in-between widths an animation hands PanelLength, at 2x in backing pixels. Widening, each step must keep the left edge where it was or move it left and the right edge where it was or move it right; growing taller, the bottom edge must never move and the top only up. It sets the lengths directly rather than filming the animation, since the runner draws too slowly to land frames inside an 80 ms step (ADR 0013 D428), so the check is the same on every run. It writes the right or bottom edge of the first 22 lengths, enlarged, as `.build/motion-strip/pill-edges-widening.png` and `pill-edges-growingTaller.png`. It is a guard, not the proof: it passed on main too (run 49405925560), as did two probes that drew the bare shape and the real PreviewView with every effect the pill uses, at 1x and 2x (runs 49410105674, 49418140455), because an offscreen drawing snaps both edges together. The jitter shows only on screen, where the window server composites the pill, so the fix rests on the arithmetic above and is confirmed by looking at the installed app. thePillWidensBeforeItGrowsTaller (D390) did not catch the jitter: it compares the pill's width and height share of the way between pill and card, never where an edge sits from one frame to the next, and it only draws the card opening, not the trace widening the pill a point at a time.

### D402. A voice that may be someone Awaaz knows offers that name, taken with one click

Where: `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.suggestions, MeetingsModel.suggesting, MeetingsModel.readVoiceprints, MeetingsModel.accept(_:undo:)), `Sources/Awaaz/Meetings/SuggestedName.swift` (SuggestedName.names(for:voiceprints:)), `Sources/AwaazSpeakers/VoiceprintMatch.swift` (VoiceprintMatch.leastSpeech), `Sources/Awaaz/Meetings/SpeakerSuggestionButton.swift` (SpeakerSuggestion, SpeakerSuggestionButton, CappedWidth, SpeakerSuggestionStyle), `Sources/Awaaz/Meetings/MeetingPeopleLine.swift` (MeetingPeopleLine), `Sources/Awaaz/Meetings/SpeakerRenameView.swift` (SpeakerRenameView), `Sources/Awaaz/Meetings/MeetingDetailView.swift` (MeetingDetailView), `Sources/Awaaz/Brand/Brand+Meetings.swift` (Brand.Meetings.suggestionWidth), `Tests/AwaazTests/SpeakerSuggestionTests.swift`, `Tests/AwaazUITests/SpeakerRenameSnapshotTests.swift`

A voiceprint names a voice only when it is near certain (ADR 0016 D23), so a voice that only may be someone is offered the name instead. In the people line under the meeting's title, an unnamed speaker within 0.65 of a voiceprint is followed by that name and a question mark in a small chip: accent text with no fill, 8 points past the name's own wash, that takes the hover wash the names use (D373) under the pointer and a pressed scale like other controls (D30), and reaches 4 points above and below its text as a name does. The words after the speaker in the line, a comma or and, belong to the chip's label, outside its wash, as they belong to a name's label (D373), so they stay beside the offer when the line wraps. With no fill at rest the accent reads 5.2:1 on the page in light mode and 7.1:1 in dark, and 4.8:1 and 6.3:1 on the hover wash, against the 4.5:1 its 11.5 point text needs; the accent wash a picked name takes (4.3:1 in light) is left out. One click names the speaker that, every line of its voice at once, as if the person had typed it, and Edit > Undo takes it back as it does a rename. VoiceOver reads the chip as Name Speaker 1 as Cy and says Speaker 1 named Cy once it is taken. The rename popover, opened from the people line or from any turn, says Sounds like and the whole name, on as many lines as it needs, with Use, read as Name Speaker 1 as Cy, for the person who opened it to type. Typing another name renames as before, and a named speaker offers nothing.

The names the popover opens from are held to one line in the people line and on a turn, and a popover's content takes the environment of the row it is attached in, the line limit with it. So in the app the reason of D421 was cut to one line (seen in an E2E picture, 2026-12-22), and by the same rule a long offered name and the line about Them (D373), while the snapshots drew the popover alone and showed them whole. `SpeakerRenameView` takes the limit off itself, so every way in is covered; the rows' font and color reach it too and change nothing, since each of its texts sets its own.

These offers, unlike the names the talk points at (D421, ADR 0007 D120), are worked out each time a settled meeting is opened or changes, never while it records or sorts, from the voiceprints as they are then, and are not stored: a name given in one meeting is offered in the next one opened, an older meeting's voices are offered names too, and no column is added. The voiceprints are read only when the meeting has an unnamed speaker with a voice and at least 30 s of speech (`VoiceprintMatch.leastSpeech`, below which no voice is judged), one query as at the end of a call (ADR 0007 D114), about 1 KB per named speaker in the store. The query has no index to use, so it reads every speaker row of every kept meeting and returns one row, with its 1 KB voice, for each speaker Meet or the person named that has a voice; meetings are kept until the person deletes them (ADR 0007 D109), so it grows for good. It runs off the main actor, as the end of a call reads them (ADR 0016 D16), and off the Swift pool, on a Dispatch queue through `TakeStore.onQueue` as every store access from a task does (ADR 0012 D75), so the page keeps drawing and scrolling while it runs; but the store is one serial database queue (`TakeStore.queue`), so a rename, a taken offer or a click on a meeting made while a scan runs waits on the main actor until that scan's read is done. A newer read cancels the one it replaces, and one that has not started its query by then never runs it: changes made within one turn of the main actor, such as a rename and the reload it makes, queue one scan, while a change made after a scan has started waits for it and then starts another. A cancelled read's answer is never shown, even for a meeting that reads the same again, as after a rename and its Undo. While it runs, the offers that still hold for the changed meeting stay, and its answer is shown, with the page's fade (D14), only if the meeting it was read for, as it was then, is still the one open; an answer for a meeting since closed or another one opened, or for one renamed since, is dropped. How long it takes on a large store is not measured. A name a speaker of the meeting already has is never offered, however either is written (D422), so two voices that sound like one person both offer it until one takes it, then neither does, which keeps D23's one voice per name and leaves a second one to the person's typing. So a voice nearer than 0.20 that the sorting left unnamed, because a nearer voice took the name or Meet gave the name to another voice, is offered nothing while that voice holds the name, and is offered it once that voice is renamed: the page never names a voice without a click. A voice with under 30 s of speech, or nearer to no voiceprint than 0.65, is offered nothing.

The offer sits in the people line because that line lists each speaker once: it shows once per voice, wraps with the names however many there are, and leaves the turns' labels as they read. A long name stops at 160 points with its whole text in the help tag and the popover. The question mark stays when a long name is cut, so a cut offer still reads as a question. The offer takes only the width its name needs, up to those 160 points (`CappedWidth`): a frame with a 160 point maximum grew into whatever width its row offered, so beside a speaker name longer than the offer, such as Speaker 1 beside Cy?, the row split its width evenly, cut the speaker's name to Speak... and left a gap after the offer, as the first recorded reference showed. The speaker's name also comes first in its item's layout (`layoutPriority`), so it keeps its whole width and the offer, which shows only beside an unnamed Speaker N, takes what is left: keeping the question mark raised the offer's least width, and without the priority the row again split its width evenly and cut Person 20? to Person...? with room to spare. Two other places were weighed: a row per offer under the people line (Speaker 2 sounds like Cy, Name Cy), plainer to read but a stack of rows past a few voices, and the offer beside every turn's label, which repeats it on each turn. A name taken from an offer is the person saying who the voice is, as typing it would be, so it is stored exactly as a typed name, the person as its source, and teaches that person's voiceprint the voice (ADR 0007 D114). For a name whose voiceprint so far came only from Meet, the first offer taken replaces that voiceprint with the taken voice, as typing the name does, since a voice is offered only with the 30 s of speech that makes the person's own naming the voiceprint; Undo puts Meet's back. Under D23 most real matches are expected to land between 0.20 and 0.65, which are the voices that would widen a voiceprint to a new microphone or room; if taking the offer taught nothing, the same person would be asked about in every meeting. A wrong click teaches a wrong voice until Edit > Undo or a rename takes it back. A name a voiceprint gives on its own still teaches nothing. A source of its own for a taken offer was tried and left: nothing reads the difference, since the voiceprints read both alike, and a build from before it read the new value as a damaged row and failed to list any meeting; every development build shares one data folder, so one offer taken in one build would have broken the others. A source a build does not know now reads as none (ADR 0007 D117).

`SpeakerSuggestionTests` checks the offers through the page's model on a real store: an unsure voice is offered the name and a far or short one is not; taking it stores the name as typed, teaches the voiceprint, says so to VoiceOver, and Undo forgets it and brings the offer back; taking one for a name only Meet taught relearns that voiceprint from the taken voice alone, and Undo puts Meet's back; the offer the people line and the turns build takes the name through the model; two voices offering one person lose it once one takes it; a voice within 0.20 that a nearer voice kept from the name is offered it once that voice is renamed; typing another name ends the offer; an answer read for a meeting no longer open, or for a meeting renamed since, is dropped; a newer read cancels the ones it replaces, so a rename and its Undo before any read runs scan once; voices with under 30 s of speech read no voiceprints; no voiceprints, a name the meeting has, or a call still recording offer nothing; and twenty voices with long and accented names are each offered theirs. Every snapshot of the popover draws it with a turn's font, color and one line limit around it, and `aLongReasonMakesThePopoverTallerInARowOfOneLine` measures it there, so a cut fails without a picture. Three snapshot tests in `SpeakerRenameSnapshotTests` show the chip beside two voices offering one name and a long and an accented name at the narrow width, twenty voices, and the popover; CI leaves out the UI tests, whose references match only the Mac that recorded them, so they are recorded and checked on a Mac.

### D421. A name the talk points at asks as a known voice does, and says the words

Where: `Sources/Awaaz/Meetings/SuggestedName.swift` (SuggestedName), `Sources/Awaaz/Meetings/SuggestionReason.swift` (SuggestionReason), `Sources/Awaaz/Meetings/SpeakerSuggestionButton.swift` (SpeakerSuggestion, SpeakerSuggestionButton), `Sources/Awaaz/Meetings/MeetingPeopleLine.swift` (MeetingPeopleLine.show), `Tests/AwaazTests/SaidNameTests.swift`, `Tests/AwaazUITests/SpeakerRenameSnapshotTests.swift`

A voice with a stored clue (ADR 0007 D120) shows the chip of D402 in the people line, the name and a question mark, and one click takes it with everything D402 says of a taken name: every line at once, stored as the person's own naming, Undo, and the voiceprint it teaches. The person has one thing to learn, not two. What differs is the reason, because "Sounds like Tom" would be untrue: `SuggestedName` holds the name and why, either the voice or the clue with the name its speaker has now, and builds the one sentence every place shows.

- The voice said its own name: This voice said "Hi, I'm Tom".
- Asked by name: Priya said "Tom, can you go next" and this voice answered.
- Greeted: Priya said "Hi, Tom" right before this voice.
- Thanked: Priya said "Thanks, Tom" right after this voice.
- Asked at length: Priya said "...you think about moving the whole launch to the second week, Tom" and this voice answered.
- The last one left: Everyone else invited is matched to a voice, so this may be Tom.

The sentence is in the chip's help and its VoiceOver hint, and in the rename popover where Sounds like stands. There the name comes first, with a question mark and Use, since the quote often holds only a first name and Use has to say what it writes; the sentence is under it, the quoted words in the accent as everything else to click in this line is, and a click closes the popover and goes to the line the way a search result does (D366). The last one left quotes nothing: its words are about another voice, and a click that lands on someone else being thanked would explain nothing, so it is plain text. The sentence takes as many lines as it needs (D402); its VoiceOver label holds all of it even when it is drawn cut, so the E2E test of the click checks that it is drawn at least two lines tall.

Three layouts were weighed for the popover: the sentence alone beside Use, as Sounds like is, which left Use without a name; the name inside the sentence ("Tom Becker, because Priya said..."), which ran to four lines with a long name; and the name over the sentence, which was taken.

A long sentence is cut to 12 words around the name, with three dots where it was cut (ADR 0017 D57), since a reason without the name in it explains nothing.

A clue is asked about only while it is still true on the page: its line must be in the meeting and still hold the words, the dots of a cut left out. The last one left also rests on the names the other voices had when the call ended, which the page cannot check again, since the invite list is gone (ADR 0017 D31). So it is asked about only until the person types a name for another voice of the meeting, right or wrong, and Undo brings it back; the person renaming themself changes nothing. A meeting still recording or being sorted asks nothing, as in D402.

### D422. The voice and the talk ask one question or none

Where: `Sources/Awaaz/Meetings/SuggestedName.swift` (SuggestedName.names(for:voiceprints:), SuggestedName.stillAsked(_:in:)), `Sources/AwaazMeetings/InviteList.swift` (InviteList.isSamePerson(_:_:)), `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.suggest(for:from:)), `Tests/AwaazTests/SaidNameTests.swift`

A voice can be near a voiceprint and be pointed at by the talk. A wrong name taken with one click also teaches a wrong voice, so the two are weighed before anything is shown:

- They mean the same person: one question, under the name the voiceprint has, so that taking it adds to that voiceprint instead of starting a second one for the same person, and with the words as the reason.
- The voice sounds like someone else: nothing is asked.
- The person the talk means has a voiceprint and this voice is farther from it than D402 would ask about: nothing is asked, since that is the voice saying it is not them.
- The voice is like nobody known, or has under 30 s of speech and cannot be judged: the clue is asked about.

For a voice the talk points at, the voiceprints of people the meeting already has are left out, whoever named them: the person, Meet, the calendar or a voiceprint. This voice is not theirs, and two different voices can be as near as 0.32 (ADR 0016 D23), so naming Speaker 4 Nadia would otherwise teach a voiceprint that takes the question away from Speaker 3. A voice with no clue is still weighed against all of them, since "Sounds like Dee" would be untrue of a voice that sounds most like Nadia.

The talk points at one voice for a person, so while it does, no other voice is asked about as that person because of how it sounds. Two voices with no clue that sound like one person still both ask, as D402 says.

A voice that can be judged waits for the voiceprints, which are read off the main actor (D402), so a question the voice would have stopped never shows for a moment first; if they cannot be read it is not asked about. When no voice of the meeting can be judged no read is needed, and the questions are there as it opens. When one can, all of them wait for the read and show together, so none moves under the pointer as another comes; a question already on the page stays through a later read while it still holds.

Whether two names are one person's is decided by the rule that reads the invite list (ADR 0017 D59). The page needs it because a voiceprint is under the name the person typed, often a first name, while the clue has the calendar's whole name, which some calendars write last name first. It also keeps the page from asking about Tom Becker once another voice of the meeting is called Tom. Two people called Tom in one meeting, one of them named only Tom, then get no question, which is the safe side.

A voice with under 30 s of speech is asked about under the calendar's name even when a voiceprint called Tom exists, so taking it can start a second voiceprint for one person. Its voice is too short to say whether this is the same Tom, and adding the wrong one's voice to a voiceprint is worse than a second voiceprint; it would also read every voiceprint for each meeting that asks anything (review of #30, 2026-12-22).

### D423. A call the calendar named goes by that title in the list, the live panel and the menu

Where: `Sources/Awaaz/Meetings/MeetingRowView.swift` (MeetingRowView.titled(_:)), `Sources/Awaaz/Meetings/MeetingListRow.swift` (MeetingListRow.title), `Sources/Awaaz/Brand/Brand+Meetings.swift` (Brand.Meetings.rowTitle, Brand.Meetings.rowLine), `Sources/Awaaz/MenuBar/MeetingPanelContent.swift` (MeetingPanelContent.title), `Sources/Awaaz/MenuBar/MeetingMenu.swift` (MeetingMenu.name(_:_:)), `Sources/Awaaz/MenuBar/MeetingWindow.swift` (MeetingWindow.init(reach:)), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.eventTitle), `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.Progress.title), `Sources/Awaaz/Meetings/MeetingDetailView.swift` (MeetingDetailView.title), `Sources/Awaaz/History/HistoryHeaderLayout.swift` (HistoryHeaderLayout), `Tests/AwaazTests/MeetingsModelTests.swift` (MeetingsModelTests.aRowLeadsWithTheTitleTheCalendarGaveTheCall(), MeetingsModelTests.theCalendarsTitleReachesTheListAndTheOpenCallBeforeAWordIsSaid()), `Tests/AwaazTests/MeetingMenuTests.swift` (MeetingMenuTests.aCallTheCalendarNamedIsSaidByItsTitleCutAsTheLastTakeIs()), `Tests/AwaazTests/MeetingSpeakersTests.swift` (MeetingSpeakersTests.theCalendarsTitleIsSaidUntilTheVoicesAreSorted()), `Tests/AwaazUITests/MainWindowSnapshotTests.swift`, `Tests/AwaazUITests/MeetingLiveSnapshots.swift` (MeetingLive.aPanelNamedByTheCalendar(name:title:)), `Tests/AwaazE2ETests/CalendarNamesTests.swift`

The calendar's title was on the open meeting, on what is copied and exported from it, and on the cards that ask about a call or say it is being kept. Where a person looks for a meeting it was missing: the Meetings list showed the first thing said, and the panel and the menu of the call being recorded said Zoom call. A person looking for the weekly sync had to know how it began (review of a real call against a real calendar, 2026-12-22).

So a titled call's row has its title first, in the size of an untitled row's text and one weight up, and what was said under it, smaller and in the second ink: the first line, or the latest one while it records (D367). Each is one line, cut at the end, so a titled row stands about as tall as an untitled one with two lines of preview. A call with no title keeps its row as it was: "Zoom call" as a title would only say again what the line under it says with the app's icon.

The panel's header says the title in place of "Zoom call" once the calendar has answered, and keeps the app's icon beside it, so which call it is stays plain; VoiceOver says both. The menu behind the panel's button says it too. A menu grows with its text, so the title is cut to the width the last take's line may have (D23, ADR 0010 D53); with Recording and the time around it, that line can be the widest in the menu while a titled call records. They say the title only once the meeting has taken it, so they never show one the saved meeting does not have, and keep saying it until the call has been saved and sorted. The page observes it as it does the lines (D367), so the row and the open call are named as the calendar answers, before a word is said. A calendar turned off during the call takes back the event's names (ADR 0017 D60) and leaves the title, on the screen as on the saved meeting. The line beside the page's Stop button and the sidebar's pill still say Zoom call: they say what is being listened to, in a few words.

A calendar's title can be of any length, where "Zoom call" never was. The open call's header gave the title its full width, so one past about 60 characters pushed the back button and the search field out of the window. It now shrinks and then ends in "..." at the page's width, on a row of its own (D135). In the list, the open call and the panel, resting the pointer on the title shows all of it. The panel is used while the call's app is in front, and macOS shows no such help in the windows of an app that is not, so the panel's window asks for it.

### D424. A call's lines reach the page without holding the window

Where: `Sources/Awaaz/Meetings/MeetingsModel.swift` (MeetingsModel.refresh(), MeetingsModel.open(_:), MeetingsModel.Page), `Tests/AwaazTests/MeetingsRefreshTests.swift`

Each stored line and each change of a live speaker used to read the whole list and the whole open meeting on the main thread, about 0.3 s a time with 500 meetings of 600 lines, so the window froze at every line of a call. Now `refresh()` does that work on a Dispatch queue (ADR 0012 D75): it reads the list and the open meeting, joins the lines into turns, compares them with what the page shows, and the main actor only puts the result on the page. The list's read is cheap because a meeting nothing was written to is not read again (ADR 0007 D121). While the store is busy with something long, such as Export All, the wait is off the main thread too. Changes that come while a refresh runs are answered by one more refresh after it, not one each.

A refresh starts from what the page shows. When that changed while it ran, because a meeting was opened, left, renamed or deleted, or the day turned, its result is dropped and it reads again, so an old answer never replaces a newer one.

A click reads only the meeting it opens, and the list comes with the page's next refresh. Opening, renaming, deleting and Undo still read on the main thread, since what they show has to be there when they return, so they still wait while the store is busy.

### D425. The preview composes the lines that show and two more

Where: `Sources/Awaaz/Preview/PreviewLines.swift` (PreviewLines, PreviewLines.kept, PreviewLines.follow(_:width:)), `Sources/Awaaz/Preview/PreviewTail.swift` (PreviewTail), `Sources/Awaaz/Preview/PreviewTextBlock.swift` (PreviewTextBlock.Lines, PreviewTextBlock.leavingTail), `Tests/AwaazTests/PreviewLinesTests.swift`, `Tests/AwaazUITests/PreviewTailTests.swift`

The block gave SwiftUI every word of the take and showed the last five lines. On a GitHub runner a change of words took 5.7 ms of the main thread at 8 words, 25 ms at 150 and 196 ms at 1,500, and at 2,400 words, about 16 minutes of speech, the test process ran out of stack (D429). So the words before the last seven lines are left out: five that show, and two to spare.

Where the cut falls decides whether the lines that stay keep their words. It has to be a line break of the whole text: cut anywhere else, 28 of 30 tries drew something else. SwiftUI does not say where it breaks a text it was not given, so TextKit 2 lays the words out in the same font at the same width. Compared with SwiftUI on the runner for 17 kinds of text (English, Arabic, Hebrew, Hindi, Chinese, Japanese, Thai, emoji, mixed directions, long words, new lines), it broke every line in the same place, where Core Text's typesetter did not. A line can start inside a word, for a word longer than a line and for languages that use no spaces, so a start is a word and an offset into it.

TextKit is not asked for the whole take each time. The starts found are kept, and the next words are laid out from a line or two before the first word that changed: a word that changes can move the break before it, and nothing earlier. Growth at the end costs a few lines however long the take is; a change near the start costs one layout of the words after it, as does growth inside one endless word, which is what a language with no spaces gives. The leaving words of a settle begin with the starts the live words had, since they are the same words.

Nothing is cut while the take has fifteen lines or fewer, about 160 words: until then the whole text is drawn, as it always was, and its breaks are checked before the first cut (D430).

### D426. A cut paragraph keeps its direction

Where: `Sources/Awaaz/Preview/PreviewLines.swift` (PreviewLines.Start.direction, PreviewLines.words(_:from:)), `Sources/Awaaz/Preview/PreviewText.swift` (PreviewText.Word.holdsRightToLeft)

A paragraph runs left to right or right to left by its first letter, which the cut can leave out: a take that begins in English and goes on in Arabic would turn around, and so would one that begins in Arabic and goes on in English. So text cut inside a paragraph gets an invisible mark of the paragraph's direction in front. Text with no right to left letters, in a paragraph that runs left to right, does not need it.

The first letter can come late: a take that opens with a few lines of numbers has no direction of its own until a word follows, and that word turns the lines before it too. So a line with no letter before it in its paragraph is not a place to go on from (D425), and the paragraph is laid out again from its start.

### D427. The tail is drawn where the whole text would be

Where: `Sources/Awaaz/Preview/PreviewWordRenderer.swift` (PreviewWordRenderer.offset(of:)), `Tests/AwaazUITests/PreviewTailTests.swift` (PreviewTailTests.everyFrameIsTheWholeTextsLastLines(_:scale:))

Lines are 21.334 pt apart, and SwiftUI rounds a text's height up to a pixel before the block lines its bottom up. How much that adds depends on the number of lines, so the same line sat up to 0.67 pt higher or lower with older lines left out, and its letters were drawn differently. The renderer moves the tail by the difference between the two roundings. The test holds frames of a scripted take against the whole text, pixel for pixel; with `AWAAZ_BENCH=1` it films every step of each motion, at both display scales, with and without reduced motion and increased contrast.

### D428. Only new words reach the text block

Where: `Sources/Awaaz/Preview/PreviewTextBlock.swift` (PreviewTextBlock.==, PreviewTextBlock.body), `Sources/Awaaz/Preview/PreviewView.swift` (PreviewView.content)

The block compares its text, width and height, so a redraw of the pill for another reason does not reach it. The lines are found, the text composed and the accessibility label, which holds the whole text, joined when one of those changes, and not on each tick of the clock.

Each tick draws the words again only while one of them moves (D443).

### D429. The preview's text is a balanced tree

Where: `Sources/Awaaz/Preview/PreviewTail.swift` (PreviewTail.composed(_:)), `Tests/AwaazUITests/PreviewTailTests.swift` (PreviewTailTests.aTakeOfAnyLengthDraws())

A `Text` made of two others is resolved by calling itself for each, so adding one word at a time to the text before it went one call deeper per word, and overflowed the stack at 2,400 words. Joining halves goes as deep as the logarithm of the count, and draws the same pixels. The cut already keeps the count small; this makes the depth safe whatever the words are.

### D430. A line that breaks elsewhere ends the cutting

Where: `Sources/Awaaz/Preview/PreviewLineCheck.swift` (PreviewLineCheck), `Sources/Awaaz/Preview/PreviewLines.swift` (PreviewLines.whole, PreviewLines.tail(of:width:)), `Tests/AwaazUITests/PreviewTailTests.swift` (PreviewTailTests.aBreakGuessedWrongNeverShows(), PreviewTailTests.aLongTakeDrawnWholeDoesNotCrash())

The cut is right only while TextKit 2 and SwiftUI break lines in the same places (D425), and a macOS update could change either. So each time the text is drawn, the renderer compares where SwiftUI's lines start with where they were expected, counted from the start of each paragraph as SwiftUI counts them. After one difference every word is given to SwiftUI again until the text is next empty, which is the next take.

A person does not see the change. While words are added, a cut falls on a line that was drawn, and compared, as one of the last lines before it: the words after it already sat on the lines they keep. Only text that changes by more than the kept lines at once, such as a rewrite at release, can be cut at a break not yet drawn; there the words are new, and at worst its oldest lines wrap again at the next change.

Drawn whole, a long take is as slow as it was before D425, and does not overflow the stack (D429).

### D431. TextKit is told to avoid a word left alone

Where: `Sources/Awaaz/Preview/PreviewLines.swift` (PreviewLines.breaking), `Tests/AwaazUITests/PreviewTailTests.swift` (PreviewTailTests.everyWordAddedBreaksWhereItWasExpected(_:))

SwiftUI breaks with the standard strategy: a paragraph whose last line would hold one word takes a second one from the line before. TextKit's default strategy does not, so the two differed at the end of such a paragraph, and once more words followed a new line the cut could fall on a break that was not drawn. The first comparison of the two (D425) had no such ending in it; the check of D430 found it. The test adds a word at a time, so every ending comes up.

### D443. The words' clock stops once the last word has settled

Where: `Sources/Awaaz/Preview/PreviewSettlingWords.swift` (PreviewSettlingWords), `Sources/Awaaz/Preview/PreviewText.swift` (PreviewText.settlesAt(firm:arrive:in:)), `Tests/AwaazTests/PreviewTextTests.swift` (PreviewTextTests.theTextSettlesWhenItsLastWordStopsChanging()), `Tests/AwaazUITests/PreviewSettlingTests.swift`

The words were drawn again on every display frame of a take, though they change only while a word fades in, turns firm or is replaced. The text knows when the last of those ends, so a task waits for that moment once and pauses the clock; new words change the moment and start it again.

An earlier try, recorded in D428, found that this costs more while the trace beside the words has a clock of its own. In the whole app it did not: on a GitHub runner at 60 Hz the main thread worked 107, 97 and 100 ms a second at 8, 25 and 750 words, against 157, 174 and 207 with the clock running, and 178 against 233 with words arriving (2026-12-26).

### D442. Core Animation moves the trace's line between levels

Where: `Sources/Awaaz/Trace/TraceLine.swift` (TraceLine, TraceLineView), `Sources/Awaaz/Take/LevelHistory.swift` (LevelHistory.glide(from:springs:)), `Sources/Awaaz/Trace/TraceView.swift` (TraceView.line), `Tests/AwaazTests/TraceGlideTests.swift`, `Tests/AwaazUITests/TraceDrawingTests.swift`

The line was drawn again by SwiftUI on every display frame of a take. Its whole path until the next level is known the moment a level arrives, so the app now hands that path to Core Animation once per level, about 12 times a second, and draws nothing in between. With the words at rest (D443) that takes the main thread from about 90 ms to 25 ms a second. Without that it saves nothing, because the words' clock still redraws every frame, so it goes in after D443 (measured on a GitHub runner at 60 Hz, 2026-12-26). The window server's own work, 230 to 330 ms a second on that runner, stays about the same.

`LevelHistory.glide(from:springs:)` samples the same function that drew each frame before: 240 times a second for the 0.25 s spring, and straight lines after it, since the scroll has a constant speed. A point enters at the right and leaves at the left when the scroll passes a whole bucket, so there are two samples around each such moment. Every sample has the same number of points, as Core Animation needs to go from one path to the next; points that are not shown lie on the last one that is. The line is laid out from the slot's right edge, so a slot that grows moves it without a new path. While it grows its right edge falls between two pixels, and SwiftUI rounds a Canvas's edge to the nearer one but cuts an AppKit view's width down. So the view is always as wide as the widest slot, which is whole, and is held at the slot's right edge: the line then lands on the same pixel as a Canvas does. The test compares the two drawings at widths and places between pixels.

A level that comes late finds the line at rest at the end of its path, as it was before.

A new path takes a frame or so to reach the window server, and by then the old one has ended, so the line rested between two levels and then caught up. Each path therefore starts `handOver` (34 ms, two frames at 60 Hz) after its level, on top of the old path, which goes on until then. The line is that much behind the sound and never has to jump. In nine films with the old and new line on the same levels, the line stood nearly still for 75 frame steps when drawn from the display clock, 153 without the hand over and 26 with it. Delays from 17 to 50 ms did equally well.

Only a line that goes on may wait. A new take can begin while the last one's line is still shown, and the line then took the new color at once and kept the old path for 34 ms: a flat line across the whole slot, bright orange, for a frame or two. `LevelHistory.continues(_:)` tells the two apart, and a line that does not continue drops its old paths.

Core Animation smooths a path's edges in its own way, and a dense zigzag came out about 5% fuller at 1x. The line is therefore drawn at twice the screen's scale and scaled down (`rasterizationScale`), which came closest to the old line of the 13 settings tried, at 1x and at 2x, for no measurable work. No pixel is now more than 39 of 255 from the old line, against 95 before. That is measured against the old line drawn offscreen. In a window at 1x, SwiftUI darkens a pixel that a line covers for the most part, and Core Animation does not, so a flat line there is about 11% lighter than it was (in light mode 136 where it was 122). At 2x it is the same. A width of 1.7 pt would match the flat line and make speech 9% too heavy, where 1.5 pt is right to 2%, so the width stays.

Over ten made-up takes (a start, talk, silence, loud, late, missing and bunched levels, a stalled main thread, a release and a short take) no point of the new path is more than 0.07 pt from the old one at the same moment of the take.
