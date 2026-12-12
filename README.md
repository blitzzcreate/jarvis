# Jarvis

A voice-driven assistant console, published as a Claude artifact.

- `index.html` is the whole HUD: reactor core, wake-word listening, spoken replies, and the panels.
- `data/feed.json` is the scores and prediction-market snapshot the page loads.
- `scripts/refresh-feed.mjs` rebuilds that snapshot from ESPN, Polymarket and Kalshi: `node scripts/refresh-feed.mjs`.
  It also writes `data/db/*.json`, one file per document of the artifact's `feed` database collection.
  An hourly scheduled task runs it, writes those documents and republishes `data/feed.json`, so an open
  page updates by itself. Followed teams live in the database document `prefs/follows`.

The page relies on artifact capabilities (speech in and out, asking Claude, and the Gmail,
Microsoft 365 and Spotify connectors), so those parts only work when it is opened on claude.ai.
