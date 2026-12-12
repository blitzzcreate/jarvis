#!/usr/bin/env node
// Builds data/feed.json: today's scores and lines (ESPN) plus the most traded
// prediction markets (Polymarket, Kalshi). The HUD reads this file on load.
import { writeFile, mkdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const OUT = join(dirname(fileURLToPath(import.meta.url)), "..", "data", "feed.json");
const LEAGUES = [
  ["NFL", "football/nfl"],
  ["NBA", "basketball/nba"],
  ["NHL", "hockey/nhl"],
];

async function getJson(url) {
  const res = await fetch(url, { signal: AbortSignal.timeout(25000) });
  if (!res.ok) throw new Error(`${res.status} from ${new URL(url).host}`);
  return res.json();
}

async function league([name, path]) {
  const j = await getJson(`https://site.api.espn.com/apis/site/v2/sports/${path}/scoreboard`);
  const games = (j.events || []).map((e) => {
    const c = e.competitions?.[0] || {};
    const side = (ha) => {
      const t = (c.competitors || []).find((x) => x.homeAway === ha) || {};
      return {
        abbr: t.team?.abbreviation || "?",
        name: t.team?.displayName || "",
        score: t.score ?? "",
        record: t.records?.[0]?.summary || "",
      };
    };
    const o = c.odds?.[0];
    return {
      id: e.id,
      date: e.date,
      state: e.status?.type?.state || "pre",
      detail: e.status?.type?.shortDetail || "",
      away: side("away"),
      home: side("home"),
      line: o?.details || "",
      total: o?.overUnder ?? null,
    };
  });
  return { league: name, games };
}

const pct = (x) => Math.round(Number(x) * 100);

async function polymarket() {
  const evs = await getJson(
    "https://gamma-api.polymarket.com/events?closed=false&order=volume24hr&ascending=false&limit=10",
  );
  return evs.slice(0, 8).map((e) => {
    const outcomes = (e.markets || [])
      .filter((m) => !m.closed && m.outcomePrices)
      .map((m) => {
        let p = 0;
        try { p = Number(JSON.parse(m.outcomePrices)[0]); } catch {}
        return { label: m.groupItemTitle || "Yes", pct: pct(p) };
      })
      .sort((a, b) => b.pct - a.pct)
      .slice(0, 2);
    return { title: e.title, outcomes, volume24h: Math.round(e.volume24hr || 0) };
  });
}

async function kalshi() {
  const all = [];
  let cursor = "";
  for (let page = 0; page < 5; page++) {
    const j = await getJson(
      `https://api.elections.kalshi.com/trade-api/v2/events?status=open&limit=200&with_nested_markets=true${cursor ? `&cursor=${cursor}` : ""}`,
    );
    all.push(...(j.events || []));
    cursor = j.cursor;
    if (!cursor) break;
  }
  return all
    .map((e) => {
      const ms = (e.markets || []).filter((m) => m.status === "active");
      const vol = ms.reduce((s, m) => s + Number(m.volume_24h_fp || 0), 0);
      const outcomes = ms
        .map((m) => ({
          label: ms.length > 1 ? m.yes_sub_title || m.subtitle || "Yes" : "Yes",
          pct: pct(m.last_price_dollars || 0),
        }))
        .sort((a, b) => b.pct - a.pct)
        .slice(0, 2);
      return { title: e.title, outcomes, volume24h: Math.round(vol) };
    })
    .filter((e) => e.outcomes.length)
    .sort((a, b) => b.volume24h - a.volume24h)
    .slice(0, 8);
}

const settle = async (label, p) => {
  try { return await p; } catch (err) { console.error(`${label}: ${err.message}`); return null; }
};

const feed = {
  generatedAt: new Date().toISOString(),
  sports: (await Promise.all(LEAGUES.map((l) => settle(l[0], league(l))))).filter(Boolean),
  polymarket: (await settle("Polymarket", polymarket())) || [],
  kalshi: (await settle("Kalshi", kalshi())) || [],
};

await mkdir(dirname(OUT), { recursive: true });
await writeFile(OUT, JSON.stringify(feed, null, 1));
console.log(
  `feed.json: ${feed.sports.map((s) => `${s.league} ${s.games.length}`).join(", ")}; ` +
    `Polymarket ${feed.polymarket.length}, Kalshi ${feed.kalshi.length}`,
);
