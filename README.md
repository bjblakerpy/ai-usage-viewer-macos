# AI Usage Viewer

A macOS menu bar app for checking how much of your paid AI subscriptions remains. **The percentages and bars show what you have left.** Alerts still use the percentage consumed. For example, the 80% usage alert means you have 20% left.

The menu bar favors the most urgent fresh limit. Click it to see each account window, when it resets, the source and age of its last reading, and a projection when enough information is available. The sparkle represents Google, the prompt represents OpenAI, and the stacked bars represent Claude.

## What it tracks

Use the **same paid account and workspace** in each local client and corresponding browser dashboard as on your other devices. A provider's shared balance already accounts for activity elsewhere. The app never adds together balances from multiple devices.

| Subscription | Source | Coverage |
|---|---|---|
| Claude | [Claude usage](https://claude.ai/settings/usage) through the optional Chrome extension and [Claude Code status line](https://code.claude.com/docs/en/statusline) | Current session and overall weekly limits. The newest observation wins for each window. The status line alone updates only when Claude Code supplies data. |
| Gemini Apps | [Gemini usage](https://gemini.google.com/usage) through the Chrome extension | Current and weekly Gemini Apps balances, separate from Antigravity. |
| OpenAI | [Codex App Server](https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md) via local Codex sign-in | Account limits returned by Codex, including shared usage where exposed. Check ChatGPT Settings → Usage for any additional limits. Local Codex session logs are a fallback. |
| Google Antigravity | [Antigravity CLI](https://antigravity.google/docs/cli/commands/usage/) via Google sign-in | Each reported model group's percentage windows. Falls back to the running desktop app's local status service if necessary. |

The viewer does not measure API billing, dollar credits, every feature-specific cap, or consumption by device. It no longer reads or renews Claude Code Keychain credentials. The old Claude product breakdown and extra-spend rows are no longer available.

## Install

Requires macOS 15.6 or later and Xcode 26 or later to build. Choose your signing team in Xcode if necessary. From this checkout run:

    make install

This tests and builds the app, replaces the copy in Applications, and launches it. For a prebuilt local bundle, copy AI Usage Viewer.app into Applications and open it instead.

- **OpenAI** — Sign in with your ChatGPT subscription in Codex. The app looks for the CLI in ~/.local/bin, /opt/homebrew/bin, /usr/local/bin and the standard ChatGPT and Codex app bundles.
- **Antigravity** — Sign in with Google in the agy CLI. Use version 1.5.22 or newer for agy usage --json. Versions 1.5.13 through 1.5.21 use the /usage command in JSON output mode.
- **Claude Code** — Optionally enable live updates in Settings. The installer saves any previous status line, runs it alongside the feed and restores it when disabled.
- **Claude and Gemini Apps** — Follow the dashboard setup below, especially if you use web or mobile apps while Claude Code is idle.

## Dashboard setup

This optional integration requires Chrome on this Mac, English-language dashboards, and /usr/bin/python3 from Apple's developer tools. Use a single Chrome profile with the intended paid accounts signed in. Keep the extension folder in a permanent location.

1. Open chrome://extensions in Chrome. Enable Developer mode, click **Load unpacked**, and choose the **Browser/extension** folder.
2. Copy the 32-letter ID from the AI Usage Viewer dashboards extension card.
3. From Terminal in the folder containing Browser, run the following, replacing EXTENSION_ID with that ID.

       /usr/bin/python3 Browser/dashboard.py --install EXTENSION_ID

4. Open or reload [Claude usage](https://claude.ai/settings/usage) and [Gemini usage](https://gemini.google.com/usage) directly. Sign in to each service if needed. Confirm that the app shows **Dashboard** and matches the remaining percentage (100 minus the displayed usage).
5. Close both dashboards. Keep a regular Chrome window open. The extension opens two inactive tabs about every five minutes, sends the readings to the local helper, and closes its temporary tabs after capture. A tab may appear briefly in the tab strip. Select the extension in Chrome's toolbar to check immediately.

The extension leaves existing tabs alone. Selecting or pinning a temporary tab transfers control to you. An incomplete or signed-out check times out after about 45 seconds. Chrome can delay checks during sleep. If readings become stale, check that you are signed in and the dashboards still show English usage labels.

**Updating an existing unpacked installation** — Copy the extension files to the same directory, open chrome://extensions and click Reload on AI Usage Viewer dashboards. Check that version 1.1.0 or newer appears. The helper registration remains valid when the extension ID stays the same.

The extension reads rendered text on the usage pages. When Claude redirects to /new#settings/usage, the script runs on /new but reads the settings dialog only when that usage fragment is present. It sends only the provider, window, percentages and reset times to a local Chrome native messaging helper. It requests no cookie or history permissions. The helper writes small JSON snapshots in ~/Library/Application Support/AI Usage Viewer. The browser and CLI accounts cannot be matched automatically. Avoid mixing accounts and allow cached readings to refresh after switching.

To disconnect, remove the extension in Chrome and remove com.aiusageviewer.dashboard.json from ~/Library/Application Support/Google/Chrome/NativeMessagingHosts. The dashboard.py helper and the two files ending in -dashboard.json can then be removed from the app support folder.

## Refresh and privacy

The app checks Codex and Antigravity independently every two minutes and on wake or popover open if the last check was at least a minute ago. **Refresh** checks both clients and rereads the local feeds. The extension checks dashboards separately. Claude Code and dashboard files are checked every ten seconds.

Readings older than ten minutes are marked stale and excluded from new alerts. Expired windows disappear until a new reading arrives. Without a reset time, the app drops the reading after thirty minutes. Account checks use the signed-in CLIs, which contact their providers. The app does not send a model prompt for quota checks. Local fallbacks may lag behind activity elsewhere. The desktop Antigravity fallback uses its local language server and may only expose one window per model.

Eight days of percentage history are saved locally for the charts and pace estimates. The app runs outside the App Sandbox for CLI access, the Claude Code status-line integration, and local fallbacks.

## Development

    swift test
    node Browser/test.js
    node Browser/test_worker.js
    python3 Browser/test_host.py
    make build

Core contains the Foundation-only parsers and projection logic. Services runs the account connectors. UsageStore schedules updates. Browser contains the optional Chrome extension and native messaging helper. The browser tests use sample text and a temporary home directory.
