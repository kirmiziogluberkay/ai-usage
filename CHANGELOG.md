# Changelog

This file lists all changes to the project, version by version. Newest version first.

> **Note:** Versions before 2.2.0 were numbered after the fact to group earlier development readably.
> The public git history starts at 2.2.1 (tag `v2.2.1`).
>
> Format: **Added** = new feature · **Changed** = existing behavior · **Fixed** = bug ·
> **Removed** = deleted things · **Security** = security/privacy

---

## [2.5.4] — 2026-12-21 · Açılır panelde daha büyük Gemini logosu (commit atılmadı)

**Değişti**
- Açılır paneldeki Gemini logosu merkez konumu korunarak 20 puntodan 26 puntoya büyütüldü (%30). Menü çubuğundaki simgeler ve paneldeki diğer logolar aynı kaldı.

---

## [2.5.3] — 2026-12-21 · ChatGPT’nin kullanılmamış 5 saatlik kotası ve metin görünümü (commit atılmadı)

**Düzeltildi**
- Codex raporundaki 5 saatlik kota sıfırlandığında menü çubuğunda ve panelde artık %100 kalan gösteriliyor. Yeni sıfırlanma saati bildirilene kadar geri sayım gizleniyor.
- Codex kullanılmamış 5 saatlik kota için sıfırlanma saati vermediğinde haftalık yüzde de görünür kalıyor.

**Değişti**
- Kota görünümünün varsayılanı açıkça metin olarak tanımlandı. Ayarlardan halka görünümü seçilebiliyor.

---

## [2.5.2] — 2026-12-21 · English user guide and consistent display formats (no commit)

**Changed**
- Translated the user guide and remaining release notes into English. Updated links in the README and code map.
- The menu bar and cover image now show percentages in English order. The panel and tooltips use English month and weekday names regardless of the Mac’s regional settings.
- The app declares English as its development language and displays English messages for network and web view errors.

---

## [2.5.1] — 2026-12-21 · Cover and settings images (no commit)

**Changed**
- Updated the cover image in the README and user guide to show Settings and Refresh in the panel footer.
- Updated the four-tab settings image and captions to include the ChatGPT sign-in option.

---

## [2.5.0] — 2026-12-21 · ChatGPT sign-in, sign-out only in Settings (no commit)

**Added**
- Settings → ChatGPT → Account (Codex): **Sign in to ChatGPT** runs the official `codex login` (browser sign-in); **Sign out ChatGPT** asks first, then runs `codex logout`. The button shows the state from `codex login status`, or "Codex not found" when the CLI is missing. The CLI is looked up in the usual install folders and inside ChatGPT.app.

**Changed**
- Sign-in and sign-out happen only in Settings: the panel footer no longer has **Claude Out** / **Gemini Out** / **Gemini In**, and the right-click menu no longer has Sign out Claude / Sign out / Sign in Gemini.
- The panel footer now shows **Settings** and **Refresh** (refreshes all services), drawn at the same size as the reset countdowns (8.5 pt → 10.75 pt).
- README, user guide and `llms.txt` describe the new footer, menu and ChatGPT account button.

---

## [2.4.4] — 2026-12-21 · docs match the current app (no commit)

**Fixed**
- README, user guide and `llms.txt` describe the logo menu bar item instead of the old `C %XX  G %XX` text, and say that a second click (or a click outside) closes the panel.
- Sources tables list ChatGPT · Codex; the Claude `REMAINING` badge, which the app no longer shows, is removed.
- Settings are described as four tabs (General with the text/ring option, Claude, Gemini, ChatGPT) instead of three.
- Privacy sections state that the ChatGPT section only reads quota events from local Codex logs, never message text or Codex credentials, and makes no network request.
- Architecture table and code map list `CodexSnapshot`; troubleshooting covers "Use Codex to refresh" and names Claude's `%–`.

---

## [2.4.3] — 2026-12-21 · OpenAI in the disclaimer, updated screenshots (no commit)

**Changed**
- `docs/hero.png` rebuilt from the running app: logo menu bar item, the ChatGPT · Codex section, and the larger reset countdowns.
- `docs/settings.png` retaken with all four tabs (General, Claude, Gemini, ChatGPT), including the rings option.
- Image alt texts in the README and user guide name ChatGPT and the fourth tab.

**Fixed**
- The README disclaimer and the user guide now say the project is not affiliated with OpenAI either, that the logos only identify each service, and that the ChatGPT section depends on the local Codex log format.

---

## [2.4.2] — 2026-12-20 · reset countdowns 10% larger (no commit)

**Changed**
- Reset countdowns under the rings in the popup panel are 10% larger (9.75 pt → 10.75 pt).

---

## [2.4.1] — 2026-12-20 · larger reset countdowns, menu bar click closes the panel (no commit)

**Changed**
- Reset countdowns under the rings in the popup panel use a 30% larger font (7.5 pt → 9.75 pt).

**Fixed**
- Clicking the menu bar item while the panel is open now closes it. Before, the outside-click monitor closed the panel on mouse down and the same click reopened it.

---

## [2.4.0] — 2026-12-20 · Quota display options (no commit)

**Added**
- The General tab now lets you enable rings for all services and saves your preference.

**Changed**
- The panel displays Claude, Gemini and ChatGPT quotas as text by default.

---

## [2.3.1] — 2026-12-20 · Panel layout (no commit)

**Fixed**
- The Gemini quota rings and update time no longer overlap the ChatGPT section.

---

## [2.3.0] — 2026-12-20 · Codex quota tracking for ChatGPT (no commit)

**Added**
- The menu bar shows the ChatGPT logo and remaining Codex quota.
- The shared panel shows usage percentages, reset countdowns and the latest report time from local Codex logs.
- The ChatGPT tab in Settings lets you hide ChatGPT and stop reading local reports.

---

## [2.2.1] — 2026-12-18 · new bundle identifier, accurate screenshots and privacy wording

**Changed**
- Bundle identifier is now `io.github.kirmiziogluberkay.aiusage` (was a personal `com.…` identifier). Existing users sign in once more, because WebKit keeps sessions per bundle identifier.
- `docs/hero.png` rebuilt from a real screenshot of the current panel: Claude reset countdowns are visible, the tagline lists all three Gemini sources, and the "100% Local" badge is replaced with "No Keychain Prompts" and "No Telemetry".
- `docs/settings.png` retaken from the running app: the refresh interval shows the real default of 60 seconds.

**Fixed**
- README and user guide no longer say requests "stay on your Mac" or that the app is "fully local": requests go directly to Claude and Google, sign-in windows open provider sign-in pages, and pages in WebKit run their own scripts.
- Cookie location in the docs now names `~/Library/HTTPStorages/<bundle id>.binarycookies` next to `~/Library/WebKit/<bundle id>`.
- `llms.txt`: "zero Keychain access" changed to "no Keychain prompts"; screenshots are no longer called social preview images.

---

## [2.2.0] — 2026-12-18 · review fixes: request loop, account checks, sign-in hardening

**Fixed**
- Request loop: when the organization could not be fetched (session expired, offline, server error), the app
  re-requested `/api/organizations` immediately and endlessly. Now network errors are retried on the normal
  refresh interval ("Offline"), and an expired session stops polling and opens the sign-in window. Before opening
  it (which clears claude.ai cookies), the app confirms the session really ended, so an error answer such as a rate
  limit does not sign the user out ("Retrying").
- Claude reset countdowns and "Resets at" tooltips were missing: `resets_at` now comes without fractional seconds,
  which the date parser did not accept. Claude usage and limit-reset dates now accept both formats.
- A closed sign-in window that is shown again is now brought to the front.
- "Sign out Gemini" is always shown in the right-click menu while Gemini is enabled (the 2.1.2 fix had been lost
  in the public release); with the Web source and no sign-in it reads "Sign in to Gemini".
- An account without limit data (e.g. a chat-only account picked by Google sign-in) showed a misleading
  100% left. It now shows `C %–` and "No limit data: check account".
- With several organizations on one account, the one with the most capabilities (the paid plan) is used instead of
  the first in the list.
- Gemini Web: whether `percentageUsed` is a fraction or a percentage is decided once per response, so a 1.0
  fraction (100%) is no longer confused with 1%.

**Changed**
- Default refresh interval is 60 s (was 30 s), minimum 30 s (was 10 s); polling pauses while the Mac sleeps.
- `Info.plist` now has `CFBundleShortVersionString` / `CFBundleVersion` 2.2.0 (was 1.0).
- README, user guide and `llms.txt`: corrected the privacy wording (WebKit does keep session cookies on disk, in
  the app's own data store), updated the right-click menu, defaults and troubleshooting, and replaced line-number
  links with file/symbol names.
- README: icon regeneration now covers the full path to `AppIcon.icns` (`sips` + `iconutil`); `llms.txt` no longer
  claims the generator writes the `.icns` itself.
- `.gitignore` reduced to the files the project actually generates (removed stale `ai_usage_app` and root `make_icon` entries).

**Security**
- Sign-in windows and their popups now check every top-level navigation: only HTTPS sign-in hosts are allowed,
  Google user-content hosts (`sites.google.com`, `docs.google.com`, `drive.google.com`, `script.google.com`) are
  blocked, and other links open in the default browser. Before, an `about:blank` popup could navigate anywhere.

## [2.1.6] — 2026-12-18 · rename source and bundle ID to `ai_usage`

**Changed**
- Renamed main source file from `claude_usage.swift` to `ai_usage.swift` and updated `run.sh`, `.gitignore`, `README.md`, `docs/guide.md`, and `llms.txt`.
- Updated `CFBundleIdentifier` in `Usage.app/Contents/Info.plist` from the old `…claudeusage` identifier to `…aiusage`.

## [2.1.5] — 2026-12-18 · public release (`ai-usage`)

**Added**
- `run.sh` creates `Usage.app/Contents/MacOS` automatically for fresh clones and targets only `Usage.app/Contents/MacOS/Usage` when restarting.
- Auto-detects `agy` CLI on first launch: defaults Gemini source to **Antigravity** if installed, otherwise **Gemini Web**.

**Fixed**
- Right-click menu shows `Sign in / Sign out Gemini` only when Gemini source is set to **Web**.

**Security**
- Published as a fresh repository without the earlier private history.

## [2.1.4] — 2026-12-18 · everything in English

**Changed**
- All Turkish text in the project was translated to English: code comments, error messages, the log line
  in `ClaudeService.fetchResets`, `run.sh` messages, `make_icon.swift`, `.gitignore` and this changelog.
  No behavior changes apart from the visible error strings ("No org ID", "agy CLI not found").

## [2.1.3] — 2026-12-18 · preparing for public release

**Added**
- `README.md` rewritten (English): requirements, build, sign-in, privacy, unofficial API warning.
- `LICENSE` (MIT).

**Removed**
- `claude_usage.py` and `requirements.txt`: the old Python version; it asked for the Claude password and stored it in the Keychain.
- Outdated local development notes.

## [2.1.2] — 2026-12-18 · Sign out for both accounts in the right-click menu

**Fixed**
- "Sign out Gemini" was only shown when the Gemini source was "Web"; since the default source is Antigravity,
  it never appeared in the right-click menu. It is now always shown while Gemini is enabled, regardless of
  the source (together with "Sign out Claude"). With the Web source and no sign-in it stays "Sign in to Gemini".

## [2.1.1] — 2026-12-18 · Claude percentage read from the precise value

**Fixed**
- Claude 5-hour and weekly percentages are now read from the API's `utilization_precise` field
  (falling back to the old `utilization`). The integer `utilization` was rounded up
  (e.g. 58.1 → 59), so the app showed one point more than claude.ai.

## [2.1.0] — 2026-12-18 · Antigravity (agy CLI) source for Gemini

**Added**
- `AntigravityService`: calls the official `agy usage --json` command directly (no shell, 15 s timeout,
  guard against overlapping runs).
- Only the "Gemini Models" group is read (5-hour and weekly limits + reset times).
- Badge in the Gemini panel showing the active source (AGY / WEB / CLI).

**Changed**
- Antigravity (agy CLI) became the default Gemini source in Settings; Gemini Web and Gemini CLI remain available.
- Web-only sign-in menu items are hidden when not in Web mode.

## [2.0.0] — 2026-12-18 · app renamed "Usage", Gemini support, security hardening

**Added**
- Gemini quota tracking with a selectable source: Gemini Web (gemini.google.com/usage) and Gemini CLI
  (`~/.gemini/oauth_creds.json`).
- Claude and Gemini in one shared panel with glowing neon section headers.
- 3-tab Settings window (General, Claude, Gemini); separate Sign out for Claude and Gemini in the right-click menu.

**Changed**
- The menu bar label switched to the compact `C %XX  G %XX` format (remaining percentage only); reset countdowns are in the panel.
- The app and executable were renamed from `ClaudeUsage.app` to `Usage.app` (bundle ID kept).
- WebKit cookie cleanup on sign out is now scoped per platform; Claude and Gemini sessions are independent.

**Removed**
- Keychain and Gmail notification code; the app no longer asks for Keychain access.
- Unused JS fetch/XHR hooks and the `/tmp` debug log.

**Security**
- `orgId` is validated and URL-encoded; strict HTTPS host checks and a sign-in popup allowlist are enforced.

## [1.8.0] — 2026-11-14 · privacy cleanup

**Security**
- The placeholder hints in the Settings email fields were changed from `sender@gmail.com` / `recipient@gmail.com`
  to "Sender email" / "Recipient email (optional)". The built program no longer contains `@gmail`.
- Email address, full name, GitHub username and a computer path were removed from `GELISTIRME_RAPORU.md`
  (replaced by placeholders).
- Commits use GitHub's no-reply address instead of a personal email.

**Added**
- `.gitignore`: `.DS_Store`, `claude_usage_app`, `make_icon`, `ClaudeUsage.app/Contents/MacOS/ClaudeUsage`.
  These files were removed from git tracking (they remain on disk).
- This file (`CHANGELOG.md`).

## [1.7.0] — 2026-11-14 · time remaining in the menu bar

**Changed**
- The "5h" label in the menu bar was replaced by the time left until the 5-hour limit resets:
  `Claude 2h 10m %92`, under an hour `Claude 45m %92`, under a minute `Claude <1m %92`.
- The time updates every 30 seconds and on every data refresh.

## [1.6.0] — 2026-11-14 · 5-hour / weekly labels

**Changed**
- Ring titles were enlarged and made bold: **5-HOUR LIMIT** (left), **WEEKLY LIMIT** (right).
- A temporary `Claude 5h %92` label was added to the menu bar (replaced by the remaining time in 1.7.0).

## [1.5.0] — 2026-11-14 · rings and menu bar show the same value

**Fixed**
- The menu bar showed the **remaining** percentage (%92) while the rings showed the **used** percentage (8%)
  at low usage. The big number on the rings is now always the **remaining** percentage; the small line below
  reads "8% used".
- The ring color uses the same color ranges as the menu bar.
- Rounding uses the same format in both places (no discrepancy for values like 7.5).

**Removed**
- Switching the rings to "remaining" mode by a threshold; unnecessary since remaining is always shown.

## [1.4.0] — 2026-11-14 · adjustable color ranges

**Added**
- The menu bar color changes with the remaining percentage:

  | Remaining % | Color |
  |---|---|
  | 70–100 | neon green |
  | 45–70 | yellow |
  | 10–45 | orange |
  | 0–10 | red |

- Settings → "Menu bar color by remaining %": the Green (70), Yellow (45) and Orange (10) lower bounds
  are adjustable. Save automatically fixes the order so that green > yellow > orange.

**Changed**
- The Settings window grew taller for the new rows.

## [1.3.0] — 2026-11-14 · menu bar as text

**Changed**
- The menu bar item shows text instead of a ring: `Claude %92` (`%100` at 100, a single digit below 10).
- The value shown is the remaining percentage; below the threshold the text turns red (became color ranges in 1.4.0).
- When no data has arrived it reads `Claude %–`.

**Removed**
- The old "Switch to text after usage reaches" setting (replaced by the red threshold, then by color ranges).

## [1.2.0] — 2026-11-14 · limit reset cards and remaining percentage on rings

**Changed**
- The "LIMIT RESETS" section moved to a card layout: a colored dot (Fable blue, Full purple) and name on the left,
  a right-aligned date (`Nov 17 · 8:59 AM`) on the right. A purple "N available" on the right of the header.
- A small gray line was added below each ring's big percentage ("92% left" / "8% used").

## [1.1.0] — 2026-11-14 · limit reset entitlements

**Added**
- A **LIMIT RESETS** section below the rings in the panel: every reset entitlement you have ("2 available")
  is listed with its name and expiry date. The panel grows with the entitlement count (up to 4 rows).
- Entitlements are read from the `cedar_ember.grants` field of the
  `/api/organizations/{id}/usage?cedar_ember=1&skip_spend=1` response. Without `?cedar_ember=1` the response
  has no entitlement info (which is why the first version saw none).
- If an entitlement's `gives_back_weekly` is `true` it reads "Fable reset", otherwise "Full reset".
  One row is added per `resets_left`.
- Expired, not-yet-started or paused entitlements are not shown.

**Changed**
- The app was consolidated into a single `ClaudeUsage.app` bundle: `run.sh` now builds this bundle directly,
  closes the old running copy and opens it. The separate `claude_usage_app` file was deleted.
- The old program left over from May was replaced with the new build in the bundle.

## [1.0.1] — 2026-11-14 · report added

**Added**
- `GELISTIRME_RAPORU.md` and `claudeUsage_GELISTIRME_RAPORU.pdf`: the project's development report.

## [1.0.0] — 2026-05-08 · security hardening

**Security**
- The Gmail app password is stored in the Keychain instead of plain-text `UserDefaults`.
- The password is passed to curl via `--netrc-file` (a temporary file with 0600 permissions) instead of a command-line argument.
- Sanitizing was added against SMTP header injection in email addresses.
- Automatic migration from old settings to the Keychain (`migratePasswordToKeychain`).

## [0.5.0] — 2026-05-08 · ring and percentage UI

**Changed**
- The "Show remaining percentage" checkbox was removed and replaced by a numeric "ring threshold" setting.
- The menu bar switches between ring and text based on the threshold.

## [0.4.0] — 2026-05-08 · email notification

**Added**
- Email notification when the quota resets (in the Python and Swift versions): separate checkboxes for the
  5-hour and 7-day limits, sender/recipient email, Gmail app password.

## [0.3.0] — 2026-05-03 · UI and logic fixes

**Fixed**
- Small UI and logic fixes in the Swift version.

## [0.2.0] — 2026-05-03 · small improvements

**Changed**
- Small improvements in the Swift version. The GitHub and local branches were merged.
- The README description was clarified.

## [0.1.0] — 2026-05-03 · first version

**Added**
- The first real code: `claude_usage.py` (Tkinter prototype) and `claude_usage.swift` (menu bar app that shows
  5-hour and 7-day usage through a claude.ai session in a WKWebView).
- App icons, the `ClaudeUsage.app` bundle, `run.sh`, `requirements.txt`.
