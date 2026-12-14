# claude-plugins

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Plugins: 5](https://img.shields.io/badge/plugins-5-informational)
![Claude Code](https://img.shields.io/badge/Claude%20Code-plugin%20marketplace-d97757)

> Five Claude Code plugins that make Claude's work visible and verifiable: set a repo up, hear when Claude is done, pick up where you left off, see what a session did, and check it against what you asked for.

[![A walkthrough page: the system map of a backup design, with the parts it adds marked](./site/assets/hero-walkthrough.jpg)](https://apurvbazari.github.io/claude-plugins/walkthrough/examples/backup-design.html)

*A page made by `walkthrough`: one self-contained HTML file. [Open the live example](https://apurvbazari.github.io/claude-plugins/walkthrough/examples/backup-design.html).*

## Install

**From Anthropic's plugin directory.** In claude.ai, open **Customize → Plugins**. In Claude Code, run `/plugin directory`. `notify`, `handoff`, `walkthrough` and `lens` are listed there today; `toolwright` will follow.

**From this repository.** All five plugins, at the latest release:

```bash
claude plugin marketplace add ApurvBazari/claude-plugins
```

```bash
claude plugin install walkthrough@apurvbazari-plugins
```

Swap `walkthrough` for any plugin name below. Each plugin works on its own.

**Coming from onboard?** onboard was removed from this marketplace, and `toolwright` replaces it. Update your copy of the marketplace with `claude plugin marketplace update apurvbazari-plugins`, then install toolwright with `claude plugin install toolwright@apurvbazari-plugins`. [toolwright's README](./toolwright/README.md#coming-from-onboard) covers project installs, removing onboard, and which command replaces each of onboard's.

## Plugins and commands

| Plugin | What it does | Commands | Works in |
|---|---|---|---|
| **[toolwright](./toolwright/)** | Sets up a project's Claude Code tooling (`CLAUDE.md`, rules, skills, agents, hooks, settings), then keeps it current with today's Claude Code docs. | `/toolwright:setup` · `/toolwright:refresh` · `/toolwright:check` | Claude Code |
| **[notify](./notify/)** | Desktop notifications on macOS and Linux when Claude finishes or needs you. | `/notify:setup` · `/notify:check` · `/notify:uninstall` | Claude Code |
| **[handoff](./handoff/)** | Saves where a session left off, and shows it again in a later one when you ask. | `/handoff:save` · `/handoff:pickup` · `/handoff:check` · `/handoff:discard` | Claude Code |
| **[walkthrough](./walkthrough/)** | Turns a session, a plugin or a codebase into one interactive HTML page with diagrams and clickable detail. | `/walkthrough:create` · `/walkthrough:document` · `/walkthrough:update` | Claude Code, Cowork |
| **[lens](./lens/)** | Reviews a session's changes against the spec and plan they were meant to follow, then tries to disprove each finding before it shows it to you. | `/lens:review` | Claude Code |

![walkthrough in use: scrolling a page, opening a part of the system map, comparing options, switching to the light theme](./site/assets/walkthrough-demo.gif)

## How they fit together

- **lens** judges and **walkthrough** draws: lens hands its review to walkthrough to render. Without walkthrough, lens writes a markdown report instead.
- **toolwright** can offer plugins for your stack while it sets up a project, such as a language-server plugin. Offers come only from your own plugin catalogue, and it installs a plugin only when you accept that named offer.
- **handoff** and **notify** stand alone.

## What they touch

None of the plugins has a server, an account or telemetry, and nothing is sent to the author. What they write stays in your project or your Claude settings folder. Every plugin README has a **What it reads, writes, and sends** section, and [PRIVACY.md](./PRIVACY.md) has the summary.

## Learn more

- [Docs site](https://apurvbazari.github.io/claude-plugins/): a page per plugin, with examples.
- Plugin READMEs: [toolwright](./toolwright/README.md), [notify](./notify/README.md), [handoff](./handoff/README.md), [walkthrough](./walkthrough/README.md), [lens](./lens/README.md).
- [Companion plugins and credits](./ACKNOWLEDGEMENTS.md): plugins that pair well with these, and the tools they rely on.
- [Contributing](./CONTRIBUTING.md): layout, branching, versioning and checks.

Built on [Claude Code](https://code.claude.com/docs/en) by Anthropic. These plugins are independent and not made or endorsed by Anthropic.

## License

[MIT](./LICENSE)
