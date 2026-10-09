# ICRC Field Hospital — agent instructions

Project rules live in `.agents/AGENTS.md` (GetX and stream lifecycle, Supabase migration policy, UI and design system, live data and realtime channels). Read it before changing code.

## UI work

The existing design system is the source of truth for UI implementation: `docs/design_system.md`, tokens in `lib/app/theme/`, components in `lib/ui/design_system/` (import `ui/design_system/design_system.dart`).

Before adding UI:

- Inspect existing components and existing screens with similar functionality.
- Reuse design tokens (`context.colors`, `context.text`, `AppSpacing`, `AppRadius`, `AppDimensions`, `AppBreakpoints`) and existing components.
- Follow the existing spacing and typography.
- Do not introduce arbitrary colours, font sizes, padding, radii or shadows.
- Do not create a duplicate component when an equivalent exists; extend it.
- Make new UI work with the global text size (up to 200%): no fixed heights around text, flexible rows, wrapping chip groups, clinical values never truncated.

`test/design_system_guard_test.dart` blocks new hard-coded colours, font sizes and radii under `lib/ui`; `test/design_system_text_scale_test.dart` checks components at 100–200%.

## Commits and pull requests

Do not add attribution to commits or pull requests: no `Co-Authored-By` trailer, no `Claude-Session` trailer or session link, no "Generated with Claude Code" line. `.claude/settings.json` turns these off too.
