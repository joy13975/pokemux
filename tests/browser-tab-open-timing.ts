import { connect } from "@/client.js";
import { readFileSync } from "node:fs";

// Tab-open timing in real Chrome (dev-browser): phone-sized viewport, coarse pointer, per-request latency
// standing in for the phone<->Mac RTT, real cmux through the owned fixture. No second CDP session: the
// extension relay mixes responses when one is attached during navigation.
// Run: POKEMUX_CANARY_SHELL=1 node tests/browser-fixture.mjs > state/diagnostic-fixture.log &
//      POKEMUX_ROOT=$PWD [NEWTAB=1] [RUNS=10] [LATENCY_MS=90] ~/.claude/dev-browser/run.sh $PWD/tests/browser-tab-open-timing.ts
// NEWTAB=1 creates a brand-new tab through the UI; otherwise it switches to an existing one.
const ROOT = process.env.POKEMUX_ROOT!;
const RUNS = Number(process.env.RUNS ?? 10);
const LATENCY = Number(process.env.LATENCY_MS ?? 90);
const LABEL = process.env.LABEL ?? "run";
const NEWTAB = process.env.NEWTAB === "1"; // create a brand-new cmux tab through the UI instead of switching to an existing one
const info = JSON.parse(readFileSync(`${ROOT}/state/browser-fixture-info.json`, "utf8"));
const logPath = `${ROOT}/state/diagnostic-fixture.log`;
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const log = (...a: unknown[]) => console.error(new Date().toISOString().slice(11, 23), ...a);
const diagnostics = () =>
  readFileSync(logPath, "utf8")
    .split("\n")
    .filter((l) => l.startsWith("Pokemux client diagnostic "))
    .map((l) => JSON.parse(l.slice("Pokemux client diagnostic ".length)));

const client = await connect();
const page = await client.page("pokemux-tab-open", { viewport: { width: 428, height: 926 } });
const tapTargets = [info.secondSurfaceId, info.shellSurfaceId];
const results: any[] = [];
let routed = false;
try {
  await page.addInitScript(() => {
    const original = window.matchMedia.bind(window);
    window.matchMedia = (query: string) => {
      const list = original(query);
      return /pointer:\s*coarse/.test(query) ? new Proxy(list, { get: (t, p) => (p === "matches" ? true : (t as any)[p] instanceof Function ? (t as any)[p].bind(t) : (t as any)[p]) }) : list;
    };
  });
  if (LATENCY > 0) {
    await page.route("**/*", async (route) => { await sleep(LATENCY); await route.continue(); });
    routed = true;
  }
  await page.setViewportSize({ width: 428, height: 926 });
  log("setup done", { LATENCY, RUNS });
  for (let run = 0; run < RUNS; run++) {
    await page.goto(`${info.origin}/fixture`, { waitUntil: "load" });
    await page.waitForSelector(".terminal .terminal-row", { timeout: 20000 });
    await sleep(4000 + LATENCY * 10); // initial tab settles; phone fit complete
    const env = await page.evaluate(() => ({ screenW: screen.width, screenH: screen.height, vv: [visualViewport!.width, visualViewport!.height], coarse: matchMedia("(pointer: coarse)").matches }));
    if (run === 0) log("page env", JSON.stringify(env));
    if (Math.min(env.screenW, env.screenH) > 600 || !env.coarse) throw new Error("page is not in phone layout: " + JSON.stringify(env));
    const target = tapTargets[run % tapTargets.length];
    const startedAfter = new Date().toISOString();
    let tapAt = 0;
    if (NEWTAB) {
      await page.locator("#appActions").click();
      await page.locator("#menuNewTab").click();
      await page.locator("#newName").fill("probe " + run);
      tapAt = await page.evaluate(() => performance.now());
      await page.locator("#saveName").click();
    } else await page.locator(`.surfacetab[data-surface="${target}"]`).click();
    let events: any[] = [];
    for (let i = 0; i < 200; i++) {
      await sleep(100);
      events = diagnostics().filter((e) => e.receivedAt >= startedAfter);
      const fit = events.find((e) => e.event === "phone-fit-ready");
      if (fit && events.some((e) => e.event === "tab-painted" && e.columns === fit.columns && e.rows === fit.rows)) break;
    }
    await sleep(500 + LATENCY * 3);
    events = diagnostics().filter((e) => e.receivedAt >= startedAfter);
    const sw = events.find((e) => e.event === "tab-switch");
    const origin = NEWTAB ? { at: tapAt, page: sw?.page } : sw;
    if (!sw) { results.push({ run, error: "no tab-switch event" }); log("run", run, "no tab-switch"); continue; }
    const same = events.filter((e) => e.page === sw.page && e.at >= sw.at);
    const rel = (e: any) => (e ? Math.round((e.at - origin.at) * 10) / 10 : null);
    const t = (name: string) => rel(same.find((x) => x.event === name));
    const streamErrors = same.filter((e) => e.event === "stream-error").map(rel);
    const fitEvent = same.find((e) => e.event === "phone-fit-ready");
    const painted = same.find((e) => e.event === "tab-painted" && fitEvent && e.columns === fitEvent.columns && e.rows === fitEvent.rows);
    const firstPaint = same.find((e) => e.event === "tab-painted");
    const row = { run, tab: target === info.secondSurfaceId ? "second" : "shell", streamFrameMs: t("stream-frame"), fitReadyMs: t("phone-fit-ready"), tabSwitchMs: rel(sw), streamErrorsMs: streamErrors, firstPaintMs: rel(firstPaint), firstPaintCols: firstPaint?.columns ?? null, paintedMs: rel(painted), paintedCols: painted?.columns ?? null, paintedRows: painted?.rows ?? null };
    results.push(row);
    log("run", JSON.stringify(row));
  }
} finally {
  if (routed) await page.unroute("**/*").catch(() => {});
  await client.close("pokemux-tab-open").catch(() => {});
  await client.disconnect();
}
const ok = results.filter((r) => r.paintedMs != null).map((r) => r.paintedMs).sort((a, b) => a - b);
const q = (a: number[], p: number) => a[Math.min(a.length - 1, Math.floor(a.length * p))];
console.log(JSON.stringify({ label: LABEL, latencyMs: LATENCY, runs: RUNS, ok: ok.length, results }));
if (ok.length) console.log(`SUMMARY ${LABEL}: tap->phone-size painted ms  min=${ok[0]} median=${q(ok, 0.5)} p95=${q(ok, 0.95)} max=${ok.at(-1)}  (n=${ok.length}/${RUNS}, per-request latency=${LATENCY}ms)`);
