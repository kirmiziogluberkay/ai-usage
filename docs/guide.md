![Usage in the macOS menu bar with the Claude, Gemini and ChatGPT quota panel open.](hero.png)

# Usage — User guide

<p align="left">
  <a href="../README.md">← README</a> &nbsp; · &nbsp;
  <a href="../llms.txt">Code map</a> &nbsp; · &nbsp;
  <a href="../CHANGELOG.md">Changelog</a>
</p>

**Usage** shows the percentage of quota you have left next to each service’s logo in the macOS menu bar. Click the logos to see when your limits reset.

## Install and run

You need **macOS 12.0 or later** and **Xcode Command Line Tools**. If the tools are missing, run `xcode-select --install` in Terminal and finish the installation before continuing.

```sh
git clone https://github.com/kirmiziogluberkay/ai-usage.git
cd ai-usage
chmod +x run.sh
./run.sh
```

The repository ships source code. The [run script](../run.sh) compiles [ai_usage.swift](../ai_usage.swift) into `Usage.app/Contents/MacOS/Usage` on your Mac and launches the app.

## Sign in for the first time

1. **Claude** opens a `claude.ai` sign-in window. Use your email address or Google account. The window closes when you sign in, and Usage starts fetching your limits.
2. **Gemini** uses Antigravity by default if the `agy` CLI is installed. Otherwise, Usage selects Gemini Web. To connect your Google account, open **Settings → Gemini → Sign in to Gemini**.
3. **ChatGPT** uses quota reports from Codex. If you need to sign in, open **Settings → ChatGPT → Sign in to ChatGPT** and finish in your browser. Run a task in Codex to generate a report.

## Read the quota panel

Click the menu bar logos to open the panel and refresh all services. Click again or click outside the panel to close it. The panel footer has **Settings** and **Refresh** buttons. Right-click the logos for **Refresh All**, **Settings…** and **Quit**.

| Source | What you see | How Usage gets the data | Badge |
| --- | --- | --- | :---: |
| Claude | 5-hour and weekly quotas, reset countdowns and available Limit Resets (`Full` / `Fable`) | A signed-in Claude session in an embedded `WKWebView` | — |
| Antigravity | 5-hour and weekly quotas for *Gemini Models* and reset countdowns | The official `agy usage --json` command | `AGY` |
| Gemini Web | 5-hour and weekly quotas and reset countdowns | A Google session at `gemini.google.com/usage` in an embedded `WKWebView` | `WEB` |
| Gemini CLI | Pro and Flash quotas and reset times | Read-only access to the OAuth token in `~/.gemini/oauth_creds.json` | `CLI` |
| ChatGPT · Codex | Up to two plan limits, such as 5-hour and weekly quotas, and reset countdowns | The latest quota report in local Codex session logs | — |

For **ChatGPT · Codex**, the menu bar shows the first limit in the panel. The panel shows up to two limits and the time Codex recorded the report. When a reported 5-hour limit resets, Usage assumes **100% left** until the next report. The countdown returns when Codex provides a new reset time. Other limits disappear when they expire. Refreshing rereads the logs. Run a task in Codex to generate a new report.

## Customize Usage

Open **Settings** to adjust the four tabs below. Click **Save** to apply your preferences. Sign-in and sign-out controls are in the individual service tabs.

- **General** controls the refresh interval, display style and colors. Usage refreshes every 60 seconds by default. The minimum interval is 30 seconds, and polling pauses while your Mac sleeps. Quotas appear as text by default. Select **Show quotas as rings instead of text** to use rings for all services.
- **Claude** lets you show or hide **Limit Resets** cards and sign out of Claude.
- **Gemini** lets you show or hide Gemini, choose Antigravity, Gemini Web or Gemini CLI, and sign in to or out of Gemini Web.
- **ChatGPT** lets you show or hide ChatGPT and sign in to or out of Codex. Hiding ChatGPT also stops Usage from reading local Codex reports.

The default colors indicate how much quota remains. Green starts at 70%, yellow at 45% and orange at 10%. Below 10%, the indicator turns red.

<p align="center">
  <img src="settings.png" width="900" alt="The General, Claude, Gemini and ChatGPT tabs in Usage Settings." />
  <br />
  <sub>Use General for display preferences and the service tabs for sources and accounts.</sub>
</p>

## Privacy and security

**Network requests.** Usage has no analytics, telemetry or intermediary server of its own. Quota requests go directly from your Mac to `claude.ai`, `gemini.google.com` or `cloudcode-pa.googleapis.com`, or through the local `agy` CLI, which connects to Google. Sign-in windows load the providers’ pages. Pages in WebKit run their own scripts as they would in a browser.

**Web sessions.** Usage does not collect or store passwords or ask for your Keychain password. WebKit stores sessions in the app’s own data store at `~/Library/WebKit/io.github.kirmiziogluberkay.aiusage` and `~/Library/HTTPStorages/io.github.kirmiziogluberkay.aiusage.binarycookies`. Usage reads the Gemini CLI token without modifying it. Signing out of Claude clears only Claude site data. Signing out of Gemini Web clears only Google and Gemini site data.

**Codex reports.** Usage looks for quota events near the end of recent `.jsonl` files in `~/.codex/sessions` or `$CODEX_HOME/sessions`. It does not extract message text, read Codex credentials or make network requests to check these limits. The account buttons run the official `codex login` and `codex logout` commands. Signing in opens your browser. Signing out asks for confirmation because it ends the Codex session on this Mac, including Codex in the ChatGPT app.

## Troubleshooting

| What you see | What to do |
| --- | --- |
| Claude shows `–%` and “No limit data: check account” | Check which account you used. Google may have selected a different account. Choose **Settings → Claude → Sign out Claude**, then sign in with the account that has your paid plan. |
| “Offline” or “Retrying” | Check your connection. If Claude is unreachable or returns an error, Usage retries at the next refresh without signing you out. |
| “Use Codex to refresh” | Run a task in Codex, then refresh Usage to load the latest quota report. |
| “agy CLI not found” | Install the [Antigravity CLI](https://antigravity.google) or choose **Settings → Gemini → Source → Gemini Web**. |

## Compatibility and affiliation

The Claude and Gemini Web endpoints are unofficial and undocumented. The ChatGPT integration depends on the local Codex session log format. Changes at Anthropic, Google or OpenAI may require an update to Usage.

Usage is an independent project with no affiliation with Anthropic, Google or OpenAI. Logos identify the services they represent.
