# Jarvis

A voice-driven assistant console, published as a Claude artifact.

- `index.html` is the whole HUD: reactor core, wake-word listening, spoken replies, and the panels.
- `data/feed.json` is the snapshot the page loads: scores, betting lines, prediction markets and the
  Kirkland, Washington forecast.
- `scripts/refresh-feed.mjs` rebuilds that snapshot from ESPN, Polymarket, Kalshi and the US National
  Weather Service: `NODE_USE_ENV_PROXY=1 node scripts/refresh-feed.mjs`.
  It also writes `data/db/*.json`, one file per document of the artifact's `feed` database collection.
  An hourly scheduled task runs it and writes those documents, so an open page updates by itself.
- Followed teams live in the database document `prefs/follows`.
- Long-term memory: every exchange with Jarvis is saved in the viewer's private database space,
  `data/users/<id>/lists/memory` (one document per sitting), with the latest 300 also kept in the browser.
- Mail: new Gmail and Outlook messages are announced while Jarvis is open (checked every 4 minutes);
  "draft a reply" saves a threaded reply in that account's Drafts. Nothing is ever sent.
- Microsoft 365 also gives calendar adds (no invitations), contact lookup and OneDrive search;
  Spotify can save to and remove from the library.
- Stay awake: once woken, Jarvis keeps listening for follow-ups without his name until told "go to sleep"
  (or "standby", "that's all"). Words heard without his name are checked first, and side talk or a TV is
  ignored. "Only respond to your name" turns this off; "stay on" turns it back on (also in the tray menu).
- "Good morning, Jarvis" gathers weather, calendar, mail, games and markets and reads a morning briefing.

The page relies on artifact capabilities (speech in and out, asking Claude, and the Gmail,
Microsoft 365 and Spotify connectors), so those parts only work when it is opened on claude.ai.

## Stocks

Ask "Jarvis, how's Apple doing?" or "watch Apple and Tesla". Quotes (real-time or 15-minute delayed) and headlines come from stockanalysis.com pages read through the Parallel Search connector. Watched tickers show on the Today panel and the ticker, refresh every 25 minutes while US markets (including pre- and after-hours) are open, and are included in the briefing. The watchlist is saved per user in the database (`jarvis/stocks`).

## Google Calendar and Canvas

Jarvis reads every Google calendar the user has (including subscribed ones such as the school's Canvas feed, which carries assignment and test due dates) alongside the Outlook calendar. The Today panel shows both, with Canvas items in amber. "What do I have to do this week?" lists everything for the next 7 days by day and class, and the morning briefing mentions schoolwork due today or tomorrow. New events go to Google Calendar by default ("add it to Outlook" to choose Outlook).

## Desktop app (Windows)

**Tabs, keys and screen control.** `desktop/hands.ps1` (written to `%LOCALAPPDATA%\Jarvis\hands.ps1`, run per command with base64 JSON arguments; its small C# helper compiles once to `hands_<hash>.dll`) lists, switches, closes and opens Chrome/Edge/Brave tabs through UI Automation, presses key combinations, types Unicode text, clicks, scrolls, and takes a look at the screen: a scaled screenshot with the front window's clickable controls outlined and numbered. The computer tool's `control_screen` runs a loop in the background (up to 25 steps): look, ask Claude (with the screenshot) for one JSON step, do it, repeat; it reports when done, stops and asks before anything that cannot be undone, treats on-screen text as data, refuses passwords, payments, command windows and key combos like Win+R, and stops on "Jarvis, stop" or Ctrl+Shift+J. From the browser it runs in the desktop app through the bridge, and the result comes back as a `note`.

**Browser + PC bridge.** Jarvis can run in Chrome (for example as a Chrome "Install page as app" window) and still control the PC: keep the desktop app open, even minimized in the tray. Both use the user's private db folder `data/users/<id>/lists/bridge/`: the browser writes a computer command to `cmd`, the desktop app runs it with the same computer tool and answers in `res`, and it writes a `hands` heartbeat (with whether desktop access is allowed). The browser writes a `voice` doc with `on` true while its page is showing and listening; then the desktop app stops listening and speaking (it becomes the "hands"). The `voice` doc also has `talk`, true once the page has been clicked and can answer out loud. When the browser's microphone is closed (another tab in front, the hour limit, a dropped connection that needs a click to restart) but `talk` is true and its heartbeat is under 25 seconds old, the desktop app becomes silent ears: it writes each phrase it hears to `heard`, and the browser answers it in its own voice and window. The desktop app then sets `ears` true in `hands`, and the browser shows "Hearing you through the desktop app". With no browser page (closed, or never clicked), the desktop app listens and answers on its own.

The same page installs as a Windows app from the Claude desktop app ("Install desktop app" button at the top, or Install as app in the artifact's menu). Updates arrive on their own; after each update, one click in the window re-allows desktop access.

In the installed app:
- **Always-on listening** through Windows speech, run by PowerShell and embedded in the page: by default Windows online speech (`desktop/listen_online.ps1`, the accurate engine; needs Online speech recognition on in Windows privacy settings), falling back automatically to offline System.Speech (`desktop/listen.ps1`, with a wake grammar for "Jarvis"). Switch engines from the tray. No click and no one-hour limit once desktop access is allowed.
- **Whisper hearing** (best): the "Upgrade hearing" button (or "Jarvis, install better hearing") runs `desktop/whisper_setup.ps1`, which downloads a pinned whisper.cpp build (b5907, `whisper-bin-x64.zip`) and the `ggml-base.en` model (or `small.en`) into `%LOCALAPPDATA%\Jarvis\whisper`, verifying SHA-256 checksums, and installs Microsoft's signed Visual C++ runtime if missing. Jarvis then runs `whisper-stream.exe` in VAD mode on the PC (no audio leaves it) and de-duplicates its overlapping transcripts. If it cannot start, Windows speech takes over.
- **Jarvis voice (Piper)**: in the desktop app Jarvis speaks with Piper, a natural neural British voice that runs on the PC. `desktop/piper_setup.ps1` downloads the pinned Piper release (2023.11.14-2, `piper_windows_amd64.zip`) and the `en_GB-alan-medium` voice (or `northern_english_male`) from Hugging Face `rhasspy/piper-voices` into `%LOCALAPPDATA%\Jarvis\piper`, verifying SHA-256 checksums (the small voice settings file is checked to be the matching Piper config). It installs once on its own after the update, or from the "Install Jarvis voice" button, the tray, or "Jarvis, install your better voice". One `piper.exe` stays loaded; each sentence goes in on a line and comes back as a WAV that the page plays and deletes. The microphone stays open, interrupting works, and if Piper fails Jarvis falls back to the Windows voice. The Voice button and tray switch between Piper and Windows voices.
- **Hearing corrections**: tell Jarvis what he keeps mishearing ("when I say Seahawks you hear sea hawks") and he rewrites it from then on (the `hearing` ability, stored in localStorage `hearFix`).
- **Tray icon** (listening on/off, mute, brief me, start with Windows), **Ctrl+Shift+J** to talk without the wake word, and **Windows notifications** for mail, timers and score alerts when the window is in the background.
- **computer** ability (`desktop/act.ps1`): open programs, websites, files and folders, media keys (play/pause/next/previous, volume, mute), lock the PC. It never deletes anything, and it won't launch programs or scripts through `open_file`.

`desktop/*.ps1` are the readable sources of the scripts embedded in `index.html`; keep them in step.
