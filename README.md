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
- "Good morning, Jarvis" gathers weather, calendar, mail, games and markets and reads a morning briefing.

The page relies on artifact capabilities (speech in and out, asking Claude, and the Gmail,
Microsoft 365 and Spotify connectors), so those parts only work when it is opened on claude.ai.

## Stocks

Ask "Jarvis, how's Apple doing?" or "watch Apple and Tesla". Quotes (real-time or 15-minute delayed) and headlines come from stockanalysis.com pages read through the Parallel Search connector. Watched tickers show on the Today panel and the ticker, refresh every 25 minutes while US markets (including pre- and after-hours) are open, and are included in the briefing. The watchlist is saved per user in the database (`jarvis/stocks`).

## Google Calendar and Canvas

Jarvis reads every Google calendar the user has (including subscribed ones such as the school's Canvas feed, which carries assignment and test due dates) alongside the Outlook calendar. The Today panel shows both, with Canvas items in amber. "What do I have to do this week?" lists everything for the next 7 days by day and class, and the morning briefing mentions schoolwork due today or tomorrow. New events go to Google Calendar by default ("add it to Outlook" to choose Outlook).
