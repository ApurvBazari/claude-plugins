# Changelog

## 1.0.0 — 2026-12-10

### Added
- **toolwright replaces onboard.** onboard is removed from the `apurvbazari-plugins` marketplace, and toolwright is listed in its place. Both set up a project's Claude Code tooling and keep it current. Why the change: Anthropic's plugin directory can't list a plugin named onboard, because another product holds that name; toolwright was built as onboard's successor; and two plugins writing the same files in one project is worse than one. After your copy of the marketplace updates, Claude Code switches onboard off at the next session start. It does not install toolwright for you. Install it with `claude plugin install toolwright@apurvbazari-plugins` (add `--scope project` for a project install). You can then remove the switched-off onboard with `claude plugin uninstall onboard@apurvbazari-plugins`. The README's "Coming from onboard" section maps each `/onboard:*` command to toolwright's and says how to remove onboard's text from a project by hand. This is also toolwright's first listed release, with a listing icon (its SVG source sits beside it in the assets folder) and listing URLs.
