![Usage — macOS menu bar showing the Claude, Gemini and ChatGPT logos with remaining percentages above the unified quota popup panel.](docs/hero.png)

<p align="center">
  <a href="#run-locally">Run locally</a> &nbsp; · &nbsp;
  <a href="#sources-and-controls">Sources &amp; controls</a> &nbsp; · &nbsp;
  <a href="#how-it-works">How it works</a> &nbsp; · &nbsp;
  <a href="docs/guide.md">User guide</a> &nbsp; · &nbsp;
  <a href="llms.txt">Code map</a>
</p>

# Usage — Claude, Gemini & ChatGPT (Codex) Quota Monitor for the macOS Menu Bar

The menu bar shows each service’s logo and remaining quota. Click to see reset countdowns and available Claude limit resets.

**ChatGPT · Codex** shows the first quota in the menu bar and up to two limits in the panel. After a reported 5-hour limit resets, Usage shows **100% left** without a countdown until Codex reports new usage. Usage reads the latest quota event from recent local session logs in `~/.codex/sessions` (or `$CODEX_HOME/sessions`). The timestamp is the report time. No chat messages are sent anywhere by this integration. Disable it in **Settings → ChatGPT**.

Usage is a single-file native macOS application built with **AppKit** and **WebKit**—zero external dependencies, zero prebuilt binaries, and no Keychain prompts. Sessions stay on your Mac; requests go straight from your Mac to Claude and Google, with no server in between, and ChatGPT limits are read from local files only.

## Run locally

Requires **macOS 12.0+** and **Xcode Command Line Tools** (`xcode-select --install`). From the repository root, run:

```sh
git clone https://github.com/kirmiziogluberkay/ai-usage.git
cd ai-usage
chmod +x run.sh
./run.sh
```

`run.sh` compiles [ai_usage.swift](ai_usage.swift) directly into `Usage.app/Contents/MacOS/Usage` and launches the app.

**First launch** · A sign-in window opens for `claude.ai` (supports standard login and Google OAuth). For Gemini, Usage automatically picks **Antigravity (`agy` CLI)** if installed, or falls back to **Gemini Web** (`gemini.google.com/usage`). Click the menu bar item anytime to open the unified panel; click it again to close it.

## Sources and controls

| Source | Limits tracked | Authentication | Badge |
| --- | --- | --- | :---: |
| **Claude** (`claude.ai`) | 5-hour & weekly remaining %, live countdowns, banked Limit Resets (`Full` / `Fable`) | Native `WKWebView` sign-in | — |
| **Antigravity** (`agy` CLI) | *Gemini Models* 5-hour & weekly remaining % + reset countdowns | Official `agy usage --json` | `AGY` |
| **Gemini Web** (`gemini.google.com/usage`) | 5-hour & weekly remaining % + reset countdowns | Native `WKWebView` Google sign-in | `WEB` |
| **Gemini CLI** (`~/.gemini`) | Pro & Flash remaining quotas + reset times | Read-only local OAuth token | `CLI` |
| **ChatGPT · Codex** (`~/.codex/sessions`) | Up to two ChatGPT plan windows (5-hour, weekly) + reset countdowns, from the latest Codex report | None: reads local Codex logs only | — |

**Interact from the menu bar** · **Left-click** the logo item (Claude, Gemini and ChatGPT logos with remaining %) to open the unified popup and trigger a fresh fetch; click it again, or anywhere outside, to close it. The panel footer has **Settings** and **Refresh**. **Right-click** for **Refresh All**, **Settings…**, and **Quit**. Signing in and out is done only in **Settings**.

**Tune colors and platforms** · Open **Settings…** for four tabs: **General** (refresh interval, text or ring display, remaining-% thresholds: green ≥ 70%, yellow ≥ 45%, orange ≥ 10%, red below), **Claude** (toggle Limit Resets cards, sign out), **Gemini** (toggle visibility, pick source, Web sign-in/out), and **ChatGPT** (toggle visibility, sign in or out of Codex). See the [user guide](docs/guide.md) for a step-by-step walkthrough.

<p align="center">
  <img src="docs/settings.png" width="900" alt="Usage Settings window showing the General, Claude, Gemini, and ChatGPT tabs side by side." />
  <br />
  <sub>Use Settings to adjust refresh and display preferences, configure Claude, choose a Gemini source, and manage ChatGPT visibility and sign-in.</sub>
</p>

### Privacy and sessions

- **Direct traffic only:** Quota requests only go to `claude.ai`, `gemini.google.com`, `cloudcode-pa.googleapis.com` (Gemini CLI source), or your local `agy` binary (which talks to Google itself). Sign-in windows load the provider sign-in pages listed below. The app adds no telemetry, analytics, or backend of its own; pages loaded in WebKit (claude.ai, Gemini, sign-in pages) run their own scripts as they would in a browser.
- **No password or Keychain storage:** The app never asks for or stores passwords and never prompts for your Keychain. Web sessions are kept by WebKit in the app's own data store (`WKWebsiteDataStore.default()`, under `~/Library/WebKit/io.github.kirmiziogluberkay.aiusage` and `~/Library/HTTPStorages/io.github.kirmiziogluberkay.aiusage.binarycookies`), the same way Safari keeps its cookies. The Gemini CLI token is only read, never written.
- **Local Codex reads only:** The ChatGPT section reads the tail of recent `~/.codex/sessions/*.jsonl` files and decodes only quota events, never message text. Reading quotas makes no network request. **Settings → ChatGPT** can run the official `codex login` (opens the ChatGPT sign-in page in your browser) or `codex logout` (asks first; signs Codex out on this Mac, including Codex in the ChatGPT app); Usage never reads the Codex token itself.
- **Scoped sign-out:** Signing out of Claude clears only `claude.ai` records; signing out of Gemini clears only Google/Gemini records, so the two sessions never interfere.
- **Sign-in host checks:** Sign-in windows and their popups only navigate to HTTPS sign-in hosts (`claude.ai`, `anthropic.com`, `google.com`, `apple.com`, `microsoftonline.com`, `okta.com`, `auth0.com`, `accounts.youtube.com`); Google user-content hosts such as `sites.google.com` are blocked, and any other link opens in your default browser.

## How it works

| Layer | What happens | Start here |
| --- | --- | --- |
| Models | Shared `UsageData`, `LimitReset` and `GeminiSource` types. | [Models](ai_usage.swift) |
| Claude service | Hidden `WKWebView` fetches `/api/organizations/{id}/usage` (`utilization_precise`) and `?cedar_ember=1&skip_spend=1` reset grants. | [ClaudeService](ai_usage.swift) |
| Gemini — Antigravity | Runs official `agy usage --json` directly via `Process` (no shell, 15s timeout, overlap guard) and reads the *Gemini Models* group. | [AntigravityService](ai_usage.swift) |
| Gemini — Web | Reads SSR quota pools (`GXU_FIVE_HOURLY`, `GXU_WEEKLY`) from `gemini.google.com/usage` via `WKWebView`. | [GeminiWebService](ai_usage.swift) |
| Gemini — CLI | Reads `~/.gemini/oauth_creds.json` (read-only) and queries `loadCodeAssist` + `retrieveUserQuota` for Gemini Pro/Flash buckets. | [GeminiCLIService](ai_usage.swift) |
| ChatGPT — Codex | Finds the newest `rate_limits` event in recent local Codex session logs (last 1 MB of up to 10 files). | [CodexSnapshot](ai_usage.swift) |
| Menu bar & panel | Logo menu bar item, compact text or Core Graphics rings, floating `UsagePanel` that a second click closes, live countdowns. | [QuotaView](ai_usage.swift) · [AppDelegate](ai_usage.swift) |
| Sign-in & settings | Isolated OAuth login windows and the 4-tab `SettingsWindowController`. | [Login](ai_usage.swift) · [Settings](ai_usage.swift) |

The [code map for AI agents and developers](llms.txt) provides a compact index of every component and build step.

<details>
<summary><strong>Technical details, preferences and icon generation</strong></summary>

### Stored preferences (`UserDefaults`)

Only non-sensitive UI preferences are stored under bundle identifier `io.github.kirmiziogluberkay.aiusage`:

| Key | Default | Purpose |
| --- | --- | --- |
| `showQuotaRings` | `false` | Settings → General → Show quotas as rings instead of text (all services) |
| `chatGPTEnabled` | `true` | Show ChatGPT and read local Codex quota reports |
| `refreshInterval` | `60` | Polling interval in seconds (minimum `30`); polling pauses while the Mac sleeps |
| `colorGreen` / `colorYellow` / `colorOrange` | `70` / `45` / `10` | Remaining-% thresholds for menu bar and rings |
| `showClaudeResets` | `true` | Show Claude Limit Resets cards inside the popup |
| `geminiEnabled` | `true` | Show Gemini in the menu bar and popup |
| `geminiSourceV2` | `antigravity` if `agy` exists, else `web` | Active Gemini source (`antigravity`, `web`, `cli`) |

### Regenerating the app icon

The icon is drawn in code by [`assets/icon/make_icon.swift`](assets/icon/make_icon.swift). To regenerate `Usage.app/Contents/Resources/AppIcon.icns`:

```sh
cd assets/icon
swiftc make_icon.swift -o make_icon && ./make_icon
mkdir -p icon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s icon_1024.png --out icon.iconset/icon_${s}x${s}.png
  sips -z $((s*2)) $((s*2)) icon_1024.png --out icon.iconset/icon_${s}x${s}@2x.png
done
iconutil -c icns icon.iconset -o ../../Usage.app/Contents/Resources/AppIcon.icns
```

The generated files (`make_icon`, `icon_1024.png`, `icon.iconset/`) are ignored by git.

### Troubleshooting

- **Claude shows `–%` and "No limit data: check account":** You are signed in to an account without a plan (for example, Google sign-in picked another Google account). Open **Settings → Claude → Sign out Claude** and sign in with the account that holds your paid plan.
- **Shows "Offline" or "Retrying":** The app could not reach claude.ai or got an error answer; it retries on the normal refresh interval without signing you out.
- **ChatGPT shows "Use Codex to refresh":** No current Codex quota report was found. Run any Codex task; the numbers update on the next refresh.
- **`agy CLI not found`:** Install the [Antigravity CLI](https://antigravity.google) or switch to **Gemini Web** in **Settings → Gemini → Source**.
- **Fresh macOS install:** Make sure Xcode Command Line Tools are installed (`xcode-select --install`) before running `./run.sh`.

</details>

## Disclaimer

This is an **unofficial, independent open-source project** and is not affiliated with, endorsed by, or sponsored by Anthropic, Google, or OpenAI. Claude, Gemini, ChatGPT, and Codex are trademarks of their respective owners, and their logos are shown only to identify each service. Claude web usage and Gemini Web usage rely on undocumented internal web endpoints, and the ChatGPT section relies on the format of local Codex session logs; any of these may change at any time. Use at your own discretion.

## License

[MIT](LICENSE) · [Changelog](CHANGELOG.md)
