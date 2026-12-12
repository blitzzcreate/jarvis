#!/usr/bin/env node
// Builds data/feed.json: today's scores and lines (ESPN) plus the most traded
// prediction markets (Polymarket, Kalshi) and the Kirkland, Washington forecast
// (US National Weather Service). The HUD reads this file on load.
// It also writes one JSON file per database document to data/db/ (NFL.json,
// NBA.json, ..., markets.json), which a scheduled task copies into the
// artifact's database so an open Jarvis page updates without reloading.
//
// FOLLOW="Chiefs,Purdue" keeps those teams' college games even when the
// college list is trimmed to ranked games and games with lines.
import { writeFile, readFile, mkdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const OUT = join(dirname(fileURLToPath(import.meta.url)), "..", "data", "feed.json");
const LEAGUES = [
  ["NFL", "football/nfl", ""],
  ["NBA", "basketball/nba", ""],
  ["NHL", "hockey/nhl", ""],
  ["CFB", "football/college-football", "?groups=80"],
  ["CBB", "basketball/mens-college-basketball", "?groups=50&limit=300"],
];
const COLLEGE_CAP = 30;
const FOLLOW = (process.env.FOLLOW || "").split(",").map((x) => x.trim().toLowerCase()).filter(Boolean);

async function getJson(url, headers) {
  const res = await fetch(url, { signal: AbortSignal.timeout(25000), headers });
  if (!res.ok) throw new Error(`${res.status} from ${new URL(url).host}`);
  return res.json();
}

const num = (x) => { const n = parseFloat(String(x ?? "").replace(/^[ou]/i, "")); return Number.isFinite(n) ? n : null; };
const oc = (side) => side ? { open: side.open?.odds ?? null, close: side.close?.odds ?? null } : null;

async function league([name, path, query]) {
  const j = await getJson(`https://site.api.espn.com/apis/site/v2/sports/${path}/scoreboard${query}`);
  let games = (j.events || []).map((e) => {
    const c = e.competitions?.[0] || {};
    const side = (ha) => {
      const t = (c.competitors || []).find((x) => x.homeAway === ha) || {};
      const rank = t.curatedRank?.current;
      return {
        id: t.team?.id || "",
        abbr: t.team?.abbreviation || "?",
        name: t.team?.displayName || "",
        short: t.team?.shortDisplayName || "",
        loc: t.team?.location || "",
        rank: rank && rank <= 25 ? rank : null,
        score: t.score ?? "",
        record: t.records?.[0]?.summary || "",
      };
    };
    const o = c.odds?.[0];
    const ps = o?.pointSpread, tot = o?.total;
    return {
      id: e.id,
      date: e.date,
      state: e.status?.type?.state || "pre",
      detail: e.status?.type?.shortDetail || "",
      tv: (c.broadcasts || []).flatMap((b) => b.names || []).slice(0, 2).join(", "),
      away: side("away"),
      home: side("home"),
      line: o?.details || "",
      total: o?.overUnder ?? null,
      book: o?.provider?.name || "",
      // Opening and current numbers, for line movement. Spread is from the home side.
      spread: ps ? { open: num(ps.home?.open?.line), close: num(ps.home?.close?.line) } : null,
      totalMove: tot ? { open: num(tot.over?.open?.line), close: num(tot.over?.close?.line) } : null,
      ml: o?.moneyline ? { away: oc(o.moneyline.away), home: oc(o.moneyline.home) } : null,
    };
  });
  if (path.includes("college") && games.length > COLLEGE_CAP) {
    const followed = (g) => [g.away, g.home].some((t) => FOLLOW.some((f) => [t.name, t.short, t.loc, t.abbr].some((n) => n && n.toLowerCase() === f)));
    const score = (g) => (followed(g) ? 4 : 0) + (g.away.rank || g.home.rank ? 2 : 0) + (g.line ? 1 : 0) + (g.state === "in" ? 1 : 0);
    games = games.sort((a, b) => score(b) - score(a)).slice(0, COLLEGE_CAP);
  }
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

// Kirkland, WA sits in the Seattle office's forecast grid cell 129,70.
const WX = { place: "Kirkland, WA", grid: "SEW/129,70" };
async function weather() {
  const h = { "User-Agent": "jarvis-home-console", Accept: "application/geo+json" };
  const base = `https://api.weather.gov/gridpoints/${WX.grid}/forecast`;
  const [hourly, daily] = await Promise.all([getJson(`${base}/hourly`, h), getJson(base, h)]);
  const pop = (p) => p.probabilityOfPrecipitation?.value ?? 0;
  const now = Date.now();
  return {
    place: WX.place,
    generatedAt: new Date().toISOString(),
    hours: (hourly.properties?.periods || []).filter((p) => new Date(p.endTime) > now).slice(0, 18)
      .map((p) => ({ t: p.startTime, temp: p.temperature, pop: pop(p), text: p.shortForecast, wind: `${p.windSpeed} ${p.windDirection}`.trim() })),
    periods: (daily.properties?.periods || []).slice(0, 8)
      .map((p) => ({ name: p.name, start: p.startTime, end: p.endTime, isDay: p.isDaytime, temp: p.temperature, pop: pop(p), wind: `${p.windSpeed} ${p.windDirection}`.trim(), short: p.shortForecast, detail: p.detailedForecast })),
  };
}

const settle = async (label, p) => {
  try { return await p; } catch (err) { console.error(`${label}: ${err.message}`); return null; }
};

const feed = {
  generatedAt: new Date().toISOString(),
  sports: (await Promise.all(LEAGUES.map((l) => settle(l[0], league(l))))).filter(Boolean),
  polymarket: (await settle("Polymarket", polymarket())) || [],
  kalshi: (await settle("Kalshi", kalshi())) || [],
  weather: await settle("Weather", weather()),
};
if (!feed.weather || !feed.weather.hours.length) {      // the weather service has off moments: keep the last forecast
  try { feed.weather = JSON.parse(await readFile(OUT, "utf8")).weather || null; } catch { feed.weather = null; }
}

await mkdir(dirname(OUT), { recursive: true });
await writeFile(OUT, JSON.stringify(feed, null, 1));
const DB = join(dirname(OUT), "db");
await mkdir(DB, { recursive: true });
for (const s of feed.sports) await writeFile(join(DB, `${s.league}.json`), JSON.stringify({ generatedAt: feed.generatedAt, ...s }));
await writeFile(join(DB, "markets.json"), JSON.stringify({ generatedAt: feed.generatedAt, polymarket: feed.polymarket, kalshi: feed.kalshi }));
if (feed.weather) await writeFile(join(DB, "weather.json"), JSON.stringify(feed.weather));
console.log(
  `feed.json: ${feed.sports.map((s) => `${s.league} ${s.games.length}`).join(", ")}; ` +
    `Polymarket ${feed.polymarket.length}, Kalshi ${feed.kalshi.length}; ` +
    `weather ${feed.weather ? feed.weather.hours.length + " h from " + feed.weather.generatedAt : "none"}`,
);
