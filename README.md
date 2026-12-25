# NotchLimits

Hover under the MacBook notch to see Claude and Codex usage by email and check when banked resets expire. Move away to close. This [NotchLimits](https://github.com/hperwin/NotchLimits) fork works with [cswap](https://github.com/kayahickindev/cswap).

![Accounts and Resets shown with the same four example accounts](Resources/dashboard.jpg)

## Reading the panel

**Accounts** opens first. Each login stays in its usual plan or seat order. The bars show the percentage **used** in each window. The large percentage on the right shows the most-used window and changes to **FULL** at 100%.

- Click an email, the usage bars or the banked reset line to open that login’s refill times and expiration dates. Click again to collapse it. Multiple logins can stay open together.
- Only **Switch** changes the active login. Pinned logins stay read-only. Codex seat labels distinguish logins that share an email.
- Emails are visible by default. Hover over a row to use its eye button, or use **Hide emails** at the top for the whole panel. Individual hides are saved by slot number. When all emails are hidden, revealing just one lasts until the panel closes. **Show emails** restores all addresses.
- The app remembers the selected view. Expanded dates collapse when you close the panel.

**Resets** lists banked resets by expiry. The card compares the next known deadline with the scheduled refill on that account. Select any row to compare its deadline. A full reset counts once and is compared with the weekly window when available. Each card names the window used.

- **24h** and **7 days** filter the list by time left. The next deadline stays visible above the list. Reopening starts with **All**.
- An amber reset indicator flags an unpaused reset expiring in the next 24 hours. The ticket beside the group name opens all resets.
- A plus sign after a count means some balances are unavailable. A dash means unknown. Zero means a confirmed empty balance. Expired grants drop out while the panel is open. Unverified, signed-out and 30-minute-old readings cannot contribute to the total.
- [Claude](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset) may report session, weekly, full or Fable resets. [Codex](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) may initially report only a count. The panel never buys or spends a reset.

The native SwiftUI and AppKit panel uses no third-party packages. It detects hover through `NSEvent.mouseLocation` without Accessibility, Screen Recording or Input Monitoring permissions.

## Where the data comes from

NotchLimits polls [this cswap fork](https://github.com/kayahickindev/cswap) (`cswap list --json`) every 60 seconds. **Switch** runs `cswap switch <slot> --json` for Claude, then refreshes. The CLI handles authentication.

If a scheduled `cswap` job appends to `~/Library/Logs/cswap-auto.log`, the panel also refreshes seconds after each run.

```bash
# 1. the data source
uv tool install --force "claude-swap[menubar] @ git+https://github.com/kayahickindev/cswap"
cswap add                          # log in your account(s), see the claude-swap docs

# 2. this app
git clone https://github.com/kayahickindev/NotchLimits.git
cd NotchLimits
Scripts/install.sh                 # builds, ad-hoc signs, installs to /Applications, launches
```

Add `--launch-agent` to start at login. If the panel has no rows, check `~/.local/bin/cswap list --json`.

### Optional Codex accounts

Link the [included reader](Scripts/nl-usage) after installing the app. It requires /opt/homebrew/bin/python3. Relaunch NotchLimits once to pick up the link. If you upgraded an existing cswap auto service, restart that service to refresh its cache with reset data.

```bash
ln -s /Applications/NotchLimits.app/Contents/Resources/nl-usage ~/.local/bin/nl-usage
```

The shim reads Claude plan types from cswap backups. It also lists seats in the business organization pinned with `cswap business`. Their Switch button passes the explicit opt-in cswap requires; automatic rotation still skips them. The panel shows populated groups in order (Claude Max, Claude Team, Codex). The first group is labeled Claude if it includes logins without a known plan.

- **Managed logins** added with `cswap codex add` use cached `cswap codex list --json --cached` readings. If the cache is cold or all readings are over ten minutes old, the reader requests a refresh. **Switch** runs `cswap codex switch` for eligible logins. Pinned logins are read-only.
- **Single login** setups use `cswap codex status --json` to read the current login (slot 99). If that fails, the shim marks a snapshot up to 30 minutes old as stale. With no usable snapshot it omits the row.

The shim passes through non-JSON `cswap` output and its exit code.

## Token counter

The number at the top of the panel counts the Claude Code and Codex tokens used on this Mac, across every account and profile: input, output, cache writes and cache reads. It needs no setup and no account access; it reads the session logs both tools already write locally:

- **Claude Code**: `~/.claude/projects`, `$CLAUDE_CONFIG_DIR/projects`, `~/.config/claude/projects`, any other `~/.claude-*` config dir, claude-swap's per-account profiles, Xcode's Claude agent, and Claude desktop's local agent sessions. Each API response is counted once, at its final usage.
- **Codex**: `~/.codex/sessions` and `~/.codex/archived_sessions` (or `$CODEX_HOME`). Forked sessions replaying their parent's history are not counted twice.

`$CLAUDE_CONFIG_DIR` and `$CODEX_HOME` are honored when they are set in the app's own environment (for example with `launchctl setenv`); the app does not read your shell's rc files.

Nothing leaves your Mac, and the number only ever goes up. The first launch counts what is still on disk, in the background (the caption says "counting" until it is done). Claude Code deletes transcripts after about 30 days by default, so history older than that is not in the total. From then on nothing is lost: a ledger in `~/Library/Application Support/NotchLimits` remembers how far into each log it has read and what that log was worth, so a relaunch reads only new lines and pruned transcripts stay counted. The app follows each log as it is written, whether or not the panel is open. If macOS drops file events, the app combines recovery requests into one scan. Under repeated drops, another recovery scan can wait up to 30 seconds. Ordinary appends still update live.

```bash
.build/debug/NotchLimits --tokens    # count once and print the totals and per-log offsets as JSON
```

For development, `NOTCHLIMITS_STATE_DIR` isolates the ledger. `NOTCHLIMITS_USAGE_CMD` overrides the usage reader with any executable that accepts `list --json`.

## Requirements

- macOS 26 (Tahoe) on Apple silicon. The panel uses the native `glassEffect` liquid glass. (An `.ultraThinMaterial` stand-in exists in the code, but only the headless `--snapshot` renderer uses it, because offscreen rendering cannot sample `glassEffect`.)
- Without a notch or with the lid closed, hover at the top center of the menu bar display. The target follows display changes.
- Xcode (the build uses `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build`).
- [this cswap fork](https://github.com/kayahickindev/cswap) for banked resets and Codex support. A compatible `cswap list --json` reader with schemaVersion 1 also works for basic Claude usage.

## Try it without hovering

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build
.build/debug/NotchLimits --demo-open              # launches straight to the open panel
.build/debug/NotchLimits --demo-open --pin-open   # ...and keeps it open with no cursor on it
.build/debug/NotchLimits --snapshot /tmp/accounts.png -dashboardMode accounts -showEmails NO
.build/debug/NotchLimits --snapshot /tmp/resets.png -dashboardMode resets -showEmails NO
```

## How the morph works

A transparent `NSPanel` stays pinned to the top of the screen. It expands before a peek and keeps a fixed frame through the animation. SwiftUI draws the panel inside it.

- **Idle**: only the small notch band remains after the close settles. The panel is click-through and polls the mouse at 20 Hz.
- **Peek**: cursor enters the hover zone under the notch and a pure-black shape grows out of the notch, driven directly by dwell progress (about 0.55s in, faster back out). It is the notch, seamlessly: no material, no border.
- **Pop**: dwell completes and a spring (response 0.36, damping 0.72) expands the shape into a glass slab that surrounds the notch: the material visibly flows around its left, right, and bottom edges, with a specular hairline tracing the cutout. Black crossfades to glass in the first 120ms; content fades in slightly after the shape lands.
- **Close**: leave the panel and after a short grace period the content fades and the shape springs back into the notch. Re-entering during the grace cancels it.

Panel height derives from the screen and the account list scrolls when it does not fit, so any number of accounts works.

## Built by an agent fleet

This app was written by parallel AI coding agents working from two documents that are kept in the repo as artifacts:

- [`SPEC.md`](SPEC.md): the master build spec. File-by-file stream ownership so agents never collide, shared interfaces spelled out verbatim so independently written streams compile against each other, exact behavioral contracts (hover physics timings, window flags, data mapping), and a machine-verifiable acceptance checklist the integrator runs in order.
- [`DESIGN-V1.1.md`](DESIGN-V1.1.md): the design pass layered on top after v1 integrated green: the notch-wrap glass shape, SF Rounded type, the Claude spark, the big binding-window percentage, and a hard code-budget rule.

If you build software with agent fleets, the shape of these two files (ownership map, verbatim interfaces, acceptance gates, then a separate ruthless design pass) is the transferable part. The current code has evolved past them (v1.2 through v1.5 added pinned-cursor hover fixes, render-server-owned animations, screen-derived panel height with scrolling, and account-name disambiguation), so treat them as the launch spec, not the current state.

## License

MIT.
