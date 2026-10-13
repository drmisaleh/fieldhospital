# Design system

The app's visual language, written down. It was extracted from what the
screens already did (the values below are the ones that occurred most in
`lib/`), not designed from scratch. Use it so a new screen looks like it
belongs.

```dart
import 'package:fieldhospital/ui/design_system/design_system.dart';
```

That one import gives you the tokens, the theme extensions
(`context.colors`, `context.text`) and the components.

| Where | What |
|---|---|
| `lib/app/theme/` | Tokens and the `ThemeData`: `app_colors.dart`, `app_typography.dart`, `app_spacing.dart`, `app_radii.dart`, `app_shadows.dart`, `app_dimensions.dart`, `app_breakpoints.dart`, `app_text_scale.dart`, `app_theme.dart` |
| `lib/ui/design_system/` | Shared components, and `design_system.dart`, the barrel |
| `test/design_system_text_scale_test.dart` | Every component at 100–200% text, phone to desktop |
| `test/design_system_guard_test.dart` | Stops new hard-coded colours, font sizes and radii |

## Rule zero

Before drawing a card, a pill, a header, a dialog or a field by hand, look in
`lib/ui/design_system/`. If something close exists, use or extend it. If a
screen needs a pattern that genuinely is new, add it to the design system
(with a text-scale test) rather than inline.

## Colours

Read colours by **role**, never by value: `context.colors.border`, not
`isDark ? Color(0xFF334155) : Color(0xFFE2E8F0)`. Each role has a light and a
dark value; the pair is the token.

| Role | Light | Dark | For |
|---|---|---|---|
| `background` | F8FAFC | 020617 | The scaffold |
| `card` | white | 1E293B | Cards, panels, dialogs, sheets, menus |
| `inset` | F8FAFC | 0F172A | A box set into a card |
| `fill` | F1F5F9 | 0F172A | Filled controls: inputs, segmented tracks, unselected chips |
| `border` | E2E8F0 | 334155 | Card borders, dividers, progress tracks |
| `borderStrong` | CBD5E1 | 334155 | Borders that must read as a control |
| `divider` | F1F5F9 | 334155 | A faint line between rows inside a card |
| `textPrimary` | 0F172A | white | Headings, the value a reader came for |
| `textBody` | 334155 | E2E8F0 | Running text, text in an inset |
| `textSecondary` | 475569 | CBD5E1 | Supporting text |
| `textMuted` | 64748B | 94A3B8 | Labels, subtitles, who/when, empty states |
| `textFaint` | 94A3B8 | 64748B | Placeholders, "none" dashes |
| `textDisabled` | 94A3B8 | 475569 | A control that cannot be used |
| `textDefault` | 475569 | 94A3B8 | What an unstyled `Text` gets |
| `iconFaint` | CBD5E1 | 475569 | An empty state's big icon |
| `accent` | 0D9488 | 14B8A6 | What can be pressed or is picked |
| `onAccent` | white | white | Text and icons on the accent |
| `selected` | accent @ .12 | accent @ .20 | Behind a selected row |
| `hover` | 0F172A @ .04 | white @ .05 | Laid over anything hovered (the theme's `hoverColor`); translucent so a coloured fill shows through |
| `success` / `successStrong` | 10B981 / 059669 | same | Done, normal, safe |
| `warning` / `warningStrong` | F59E0B / D97706 | same | Pending, attention |
| `danger` / `dangerStrong` | EF4444 / DC2626 | same | Critical, destructive, failed |
| `info` / `infoStrong` | 3B82F6 / 1D4ED8 | same | Informational |
| `navBackground`, `navAccent` | 1E293B, 14B8A6 | 0F172A, 14B8A6 | The sidebar (dark in both modes) |
| `tabStrip`, `tabStripBorder` | F1F5F9, CBD5E1 | 090E17, 1E293B | The chart-tab strip |

- **The accent is teal.** It is lighter in dark mode, because 0D9488 is under
  4:1 on a dark card. Where there is no `BuildContext` or a `const` is needed,
  `AppTheme.action` is the light teal. Blue is no longer an accent.
- **Tints.** A pill, icon tile or tinted box is its hue at
  `AppOpacity.tint` (0.12), or `tintStrong` (0.15) behind a pill's text, with
  a border at `tintBorder` (0.3). Use `AppColors.tint(hue)` and
  `AppColors.tintBorder(hue)`.
- **Meaning hues keep their own definitions.** A lab flag
  (`LabResultFlag.color`), a triage level (`ErTriageLevel.color`; `MciTheme` uses the same shades), an
  allergy tier, an order's standing, a category: these say something, so they
  live next to what they mean, not in the theme. The blue literals that remain
  are such hues; `test/action_colour_test.dart` lists them.
- `AppPalette` holds the raw shades, for meaning hues and const contexts.
  Don't use it for a role that `AppColors` has.

## Typography

Pick a style by what the text **is**. Font sizes are logical: the user's text
size scales all of them.

| Style | Size / weight | Colour (via `context.text`) | For |
|---|---|---|---|
| `display` | 32 bold | primary | Sign-in, splash |
| `pageTitle` | 24 bold | primary | A portal's or page's title |
| `pageTitleCompact` | 20 bold | primary | The same below the compact breakpoint |
| `pageSubtitle` | 13 | muted | The line under a page title |
| `dialogTitle` | 18 bold | primary | A dialog's title |
| `sectionTitle` | 16 bold | primary | A section of a card or page |
| `cardTitle` | 14 bold | primary | A card's or row's title |
| `bodyLarge` | 16 | body | Prominent running text |
| `body` | 14 | body | Running text |
| `bodySmall` | 12 | secondary | Dense text, a row's second line |
| `label` | 12 w600 | muted | A field's or value's name |
| `caption` | 11 | muted | Who and when, counts, hints |
| `overline` | 10 bold, +0.5 | muted | Uppercase group labels |
| `badge` | 11 bold | (the hue) | Pill text |
| `button` | 14 w600 | (the button's) | Buttons |
| `tableHeader` | 11 bold, +0.5 | muted | Column headers |
| `tableCell` | 13 | body | Table cells |
| `clinicalValue` | 13 bold | primary | A result, a dose, a vital sign |
| `statValue` | 24 bold | primary | A stat card's figure |
| `clinicalMeta` | 11 | muted | Units, ranges, who recorded it |
| `helper` / `error` | 12 | muted / danger | Under a field |

```dart
Text(patient.name, style: context.text.cardTitle)              // themed colour
Text('PENDING', style: AppTypography.overline)                   // const shape
Text(dose, style: context.text.clinicalValue.copyWith(color: c)) // a meaning hue
```

The Material `TextTheme` slots are filled from the same styles, so
`ListTile`, `AlertDialog`, `DataTable` and bare `Text` match.

## Spacing, radius, elevation

**Spacing** (`AppSpacing`): `xxs` 2, `xs` 4, `sm` 8, `md` 12, `lg` 16, `xl` 24,
`xxl` 32, `xxxl` 48. The half-steps the screens use are `xsPlus` 6, `smPlus` 10,
`mdPlus` 14 and `lgPlus` 20. Semantic steps:

- `page`: 24, or 16 below the compact breakpoint.
- `card`: 16.
- `dialog`: 24.
- `section`: 24, between sections.
- `field`: 12, between form fields.

`AppInsets` holds the common `EdgeInsets`: `card`, `cardDense`, `dialog`,
`page`, `badge`, `field` and `button`. `AppInsets.pageFor(width)` picks the page
padding for a width.

**Radius** (`AppRadius`):

- `badge` 6
- `button` 8 (also chips and small icon tiles)
- `input` 12
- `inset` 12
- `card` 16
- `dialog` 16

Each has a `*All` `BorderRadius` constant.

**Elevation.** The app is flat. Cards have a border and no shadow.
`AppShadows.card(colors)` is for a card that floats over others, such as a
dashboard tile. `AppShadows.raised` is for a segmented control's thumb.

**Dimensions** (`AppDimensions`):

- Icons: 14, 16, 18, 20 and 24, plus 48 for empty states.
- Minimum heights: buttons and inputs 40, touch targets 48.
- Sidebar widths.
- Dialog widths: 420, 480, 640 and 820.
- Content widths: form 860, reading 1100, content 1400.

## Components

| Component | Use it for | Notes |
|---|---|---|
| `AppCard` | Any bordered panel | `elevated`, `onTap`, `color`/`borderColor` for a stateful card. Domain cards (patient, order, request) are an `AppCard` with their own content. |
| `AppInset` | A box inside a card | |
| `AppIconTile` | An icon on its tinted hue | `small` / `medium` (section) / `large` (dialog) / `page` sizes; `circle` |
| `AppSectionHeader` | A section's title row | Title in the section hue by default (`tintTitle: false` for primary). `trailing` for a count or action. |
| `AppPageHeader` | The top of a portal or page | Icon tile, title, subtitle and actions. Stacks the actions under the title when narrow or at large text. |
| `AppBadge` | A status pill | Always give a meaningful hue; `AppBadge.neutral` otherwise. `outlined`, `uppercase`, `icon`. |
| `AppStatCard` | A metric tile; `compact: true` for one line above a worklist | The title may ellipsise; the figure never does. |
| `AppDetailRow` | Label ... value | 2:3 split. Stacks when narrow. `.custom` for a widget value. |
| `AppEmptyState` / `.card` | Nothing to show | Icon, title, message, optional action |
| `AppLoadingState` | Waiting | |
| `AppErrorState` | Could not load | `onRetry`. For a failed action use `AppToast.error`. |
| `AppDialog` + `showAppDialog` | A form dialog | Header with tile and close, scrolling body, wrapping actions. `AlertDialog` is still right for a yes/no question; the theme styles it to match. |
| `AppSearchField` | A search box | No fixed height |
| `AppTabBar` | A segmented control (pill tabs) | Grows with text; scrolls at large text if labels don't fit. `fitContent: true` sizes it to its labels, for a switch that shares a header row with buttons |
| `AppToast` | Feedback after an action | `success`, `error` (stays), `warning`, `info` |
| `AppButtonStyles` | Button styles the theme can't infer | `destructive`, `filledIn(hue)`, `dense()` |
| `AppChoiceGroup` / `AppMultiChoiceGroup` | One pick, or any number, from a few options | A label over wrapping chips: every option in view, nothing to scroll at large text. `clearable` lets the picked chip be tapped off; a null `onChanged` makes it read-only. |
| `AppChip.fill` | A chip's own colours | Pass to a chip's `color`: `selected`, `unselected`. Never `selectedColor` (test/app_chip_test.dart). |
| `AppSignaturePad` + `AppSignaturePadController` | Signing on the screen (consent) | The drawing area keeps `AppDimensions.signaturePadHeight` at every text size; label, hint and Undo/Clear wrap. Takes the stroke from a scrolling dialog. `toPng()` exports dark ink on a light ground in either theme. |

**Buttons.** Use `FilledButton` for the main action of a view, one per view.
Use `OutlinedButton` for a second action, and `TextButton` for Cancel and for
actions inside rows. Destructive actions take
`FilledButton(style: AppButtonStyles.destructive(context))`. The theme sets the
shapes and colours, so don't pass `shape` or `backgroundColor` unless the hue
means something.

**Chips.** A chip in the theme's colours needs nothing. A chip in its own
hue takes `color: AppChip.fill(context, selected: hue)`, with `unselected:`
in place of `backgroundColor`. Given `selectedColor`, a Material 3 chip fades
in from the scheme's selected colour, so every pick flashed another colour
first. On a strong fill, give the label a light colour (`colors.onAccent`).

**Fields.** A plain `TextField` or `TextFormField` with
`InputDecoration(labelText: …)` is already in the app's style. It is filled,
has radius 12 and focuses in teal. Don't pass `border:` or `fillColor:`.

Some older helpers now delegate to these components:
`buildEncounterSectionHeader`, `buildEncounterDetailRow`,
`buildDashboardDailyStatCard` and `ActionStatusBadge`. Prefer the component in
new code.

## Responsive layout

Measure the width you were **given** (`LayoutBuilder`), not the screen. A
portal sits inside the shell, beside the sidebar.

| Breakpoint | Value | Below it |
|---|---|---|
| `AppBreakpoints.compact` | 640 | Headers stack their actions; toolbars wrap; page padding 16 |
| `AppBreakpoints.navigation` | 768 (screen) | The sidebar becomes a drawer |
| `AppBreakpoints.phone` | 850 | One card per row on surfaces (4 columns) |
| `AppBreakpoints.twoColumn` | 900 | Forms keep one column |
| `AppBreakpoints.split` | 960 | An encounter's two panes (7 : 5) stack |
| `AppBreakpoints.tablet` | 1000 | Surfaces go from 8 to 12 columns |

- Large text makes a layout behave as if it were narrower. Compare
  `width / AppDimensions.textFactor(context)` with a breakpoint when the
  decision depends on how much text fits. `AppPageHeader` and `AppDetailRow`
  do this.
- Groups of chips and buttons go in a `Wrap`, not a `Row`.
- Cap reading content at `AppDimensions.contentMaxWidth`, and forms at
  `formMaxWidth`.

## Text size (accessibility)

Each user picks a text size in **Profile > Appearance Preferences > Text
Size**: 100, 110, 125, 140, 160, 180 or 200%. It is stored on their profile
(`profiles.text_scale`), so it follows them to any device, including a shared
tablet after a badge switch. It resets to 100% on sign-out.

How it works:

1. `AuthController` puts the profile's value into `AppTextScaleController`.
2. `AppTextScaling`, in `main.dart`'s `builder` above every route, dialog and
   the lock screen, replaces the `MediaQuery` text scaler with
   `PreferenceTextScaler`. That is the platform's scaler (the OS
   accessibility size) times the user's choice, capped at 2.0.
3. Every `Text` already reads `MediaQuery.textScalerOf(context)`, so nothing
   else is needed for text to grow.

What a screen must do is let the layout grow with the text. Treat 200% as a
normal state, not an edge case.

| Do | Don't |
|---|---|
| `ConstrainedBox(constraints: BoxConstraints(minHeight: 40))` | `SizedBox(height: 40, child: Text(...))` |
| `Expanded` / `Flexible` around text in a `Row` | Two `Text`s in a `Row` with nothing flexible |
| `Wrap` for chips and button groups | A `Row` of chips |
| Let labels and clinical values wrap | `maxLines: 1, overflow: ellipsis` on a dose, a result, a drug name |
| Ellipsis only where truncation is harmless and the full text is a tap away (a tab title, a stat card's heading) | Shrinking text to fit |
| `AppDimensions.scaled(context, 140)` for an extent that must be fixed (a grid's `mainAxisExtent`, a synchronised table's rows and pinned column) | `childAspectRatio` grids around text |
| `AppDimensions.forText(context, 40, fontSize: 12)` for a bar whose height a parent needs (`PreferredSize`, `toolbarHeight`) | `toolbarHeight: 62` |
| Pass `textScaler: MediaQuery.textScalerOf(context)` into a `CustomPainter`'s `TextPainter` | A `TextPainter` without a scaler |
| `MediaQuery.withNoTextScaling` around a print preview or badge, which must match the paper | Anything else under `withNoTextScaling` |
| — | `fontSize * factor`, `textScaleFactor`, or clamping the scaler in a widget |

Test a new screen or component at 200% on a 360px-wide view. Add it to
`test/design_system_text_scale_test.dart` if it is a component. A
`RenderFlex overflowed` in a widget test fails the test.

## Do and don't

```dart
// Don't
Container(
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: isDark ? const Color(0xFF1E293B) : Colors.white,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
  ),
  child: Row(children: [
    Icon(Icons.science, color: const Color(0xFF0D9488)),
    const SizedBox(width: 10),
    Text('Results', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
    const Spacer(),
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: Colors.red.withOpacity(.15), borderRadius: BorderRadius.circular(6)),
      child: const Text('2 critical', style: TextStyle(fontSize: 11, color: Colors.red)),
    ),
  ]),
)

// Do
AppCard(
  child: AppSectionHeader(
    icon: Icons.science,
    title: 'Results',
    trailing: AppBadge(label: '2 critical', color: context.colors.dangerStrong),
  ),
)
```

- Do read `isDark` only to choose between two **meaning** hues that genuinely
  differ by mode. Don't use it for surfaces and text, which have roles.
- Do pick spacing from `AppSpacing`. If a value isn't there, the layout is
  usually asking for a neighbouring step.
- Don't add gradients, extra shadows, larger radii or new colours to make one
  screen stand out. Consistency is the goal.

## State of the migration

The tokens and components are new; most screens still carry their old
literals. The guard test freezes those counts per file: a file may lose
literals, never gain them, and new files start at zero. When you touch a
screen, move what you touch onto tokens and components, then run
`dart run tool/design_system_baseline.dart` to lower its baseline.

Known gaps, in rough order of value:

- About 1,600 `isDark ? X : Y` surface and text ternaries, and about 400 teal
  literals used as the accent.
- About 180 hand-drawn pills. `AppBadge` should replace them.
- Around a dozen private stat-card copies. `AppStatCard` should replace them.
- Around ten empty-state helpers. `AppEmptyState` should replace them.
- About 35 custom dialogs. `AppDialog` should replace them.
- Every portal opens with `AppPageHeader` except MCI, whose standby and
  incident headers are still its own.
- In the medication grid, drug names in the pinned regimen column still
  ellipsise inside fixed-height rows. The rows need to grow together with
  the grid.
- A long text result in a lab flowsheet cell can overflow its column.
- About 280 `Row`s with two or more `Text`s and no `Flexible`. They are the
  likeliest to overflow at 200% on narrow screens. The densest are in the
  inpatient portal, clinical plan form, surgical dossier and surgery calendar.
