**Suite 2 done on staging `:8788` (live `:8787` untouched). 12/13 pass, 1 real finding.**

**1. Readiness honesty fixed (your catch)**
- `science.js`: added `confidence` (`high|medium|low|none`). When `sleep`, `nocturnal_rhr`, `hrv` are all null → `score: null`, `band: "no_data"` (or `"load_only"` if TSB exists). No more synthetic 80.
- `analytics.js`: same rule — `{score: null, label: 'No data'}` with zero recovery telemetry.
- UI: Readiness card shows **“Wear the band overnight to unlock readiness.”** instead of a number; `readinessScore` now `int?`.
- `fuzz.test.js` assertion updated → passes.

**2. Perf hygiene**
- `img.dispose()` added right after `toByteData()` in the 3× sticker export.
- `ZenCumulativeChart` was already static (no scrub). `ZenScrollableBarChart` still builds 52 `Text` widgets — fine, but TextPainter caching is queued, not done.
- Release APK is still fat **72.1 MB**; `--split-per-abi` not run yet (queued).

**3. Suite 2 results (5y seed = 525,600 samples, 1,825 days, 1,200 workouts, 392 MB workouts file)**
| Check | Result |
|---|---|
| overview `granularity=week&range=ALL` cold | **154 ms** |
| PMC warm p95 | **4 ms** |
| gzip | **on** (3,015 B vs ~30 KB raw) |
| 20-worker storm (240 req: samples/annotate/pmc/records) | 15.4 s, **0 failures**, annotations intact, **0 duplicate canonical_ids** |
| 10× random `kill -9` mid-write | **10/10 restarts**, **all JSON/JSONL parse**, **no `.tmp` leftovers** |
| 5 concurrent Strava pushes | 5/5 responded, **0 token refreshes** (mutex held; scope check short-circuits first) |
| **RSS after 5y load** | **1,357 MB** ← **FAIL (limit 600 MB)** |

**The one genuine defect:** `healthStore.readAll('workouts')` loads the entire workouts JSONL (392 MB at 5y) into memory to build `workout_index.json`. Fix: strip `track` before indexing (projection read) and/or move 1 Hz tracks to per-workout files. At 1 year it's ~270 MB — survivable but trending wrong.

**Also fixed en route:** `/api/workouts/annotate` was shadowed by the `/api/workouts/*` sync-queue route → returned `unknown endpoint`. Now routed explicitly (verified 200).

**Unverified:** `gfxinfo` framestats — tablet still disconnected (`no devices`). Reconnect + say **go** to capture p90/p95/p99, and I'll also run `--split-per-abi`.

**Altitude + BMI shipped, deployed (`pm2 22`), pushed to both repos.**

**1. Altitude summary (actual + heat-equivalent)**
- `science.js`: `heatEquivalentAscent(gain, heatPenaltyPct)` = `gain × (1 + p/100)` — the climb that would cost the same in cool air. Rationale: heat raises metabolic cost by p%, so N m of climbing in heat costs like N·(1+p) m when cool.
- Also `altitudeSummary()` → `{elev_gain_m, elev_loss_m, elev_equivalent_m, climb_per_km_m, heat_penalty_pct}`.
- Per-run `analytics.json` and `daily_rollup` now carry `elev_gain_m / elev_loss_m / elev_equivalent_m / heat_penalty_pct`.
- `GET /api/analytics/overview` returns an `elevation` block for the selected range.
- UI (`workouts_screen.dart`): row under the progress bars — `⛰ Elevation 1727 m actual ≈ 1821 m heat-equivalent`.
- **Live on your data (6M, 290 km):** actual **1727 m** → heat-equivalent **1821 m** (+5.4%).
- Honest gap: `elev_loss_m` is **0 for Strava activities** (Strava stores gain only). Loss will populate for Band/stream runs once GPS streams are decoded.

**2. BMI**
- `computeBmi(weight, heightCm)` → `{value, category, weight_kg, height_cm}` (null if height missing).
- `athlete_profile` gained `height_cm` (null by default) + `PATCH /api/profile` accepts it.
- `daily_rollup` carries `recovery.bmi`; `PmcSnapshot` exposes `bmiValue`/`bmiCategory`.
- UI: **Settings → Body & BMI** editor (height cm / weight kg) and a **BMI card on Data** showing `19.7 · Healthy range`. Until height is set it reads “Set height to track BMI weekly”.
- Caveat: BMI only changes when weight changes (Strava profile weight or your edit) — there's no scale feed, so weekly movement is weight-edit driven, not measured.

**3. Perf side-quest done**
- `--split-per-abi` release build: **arm64 26.5 MB** (was 72.1 MB fat), v7a 22.9 MB, x86_64 28.7 MB.

**Verification:** `science.test.js` 11/11 · `fuzz.test.js` pass · `flutter analyze` 0 errors/0 warnings · `flutter test` 15/15 (settings golden regenerated for the new row).

**Still unverified:** tablet disconnected → no `gfxinfo` p90/p95/p99 capture yet. Reconnect + **go** and I'll grab it.

**Risk & Phase shipped (Step 1 + 2 + partial 3), all 6 fixes baked in, backtested on real data, deployed & pushed.**

**Backtest over your 415-day reconciled history**
| Phase | Share |
|---|---|
| maintenance | 55.9% |
| base | 28.0% |
| build | 6.0% |
| detraining | 6.0% |
| recovery | 4.1% |

| Flag | Fires | Verdict |
|---|---|---|
| `long_run_spike` | 30 (7.2%) | ok — your real spiking weeks |
| `ctl_ramp` | 21 (5.1%) | ok |
| `deep_fatigue` | 9 (2.2%) | ok after CTL-relative rescale |
| `no_easy_day` | 14 (3.4%) | ok |
| `return_from_layoff` | 1 (0.2%) | ok |
| `monotony_strain` | 0 | **by design** — your monotony max is 1.28, never near 2.0 (varied training = good) |
| `sleep_debt`/`short_sleep`/`rhr_elevated`/`hrv_suppressed` | 0 | **no data** — 0 of 415 days have sleep stages or nocturnal RHR since the band reset |
| `pain_report`/`active_injury` | 0 | **no self-report yet** (UI now collects it) |

**The 6 fixes you asked for**
1. **Citations corrected** — Frandsen/Nielsen *BJSM* 2025;59:1203–1210; Milewski flagged as adolescent data (recovery guardrail only); the morning check is “Soreness (optional)”, not mislabelled Hooper.
2. **Spike rule upgraded** — baseline = longest run in **preceding 30 days excluding today**, ignores runs <500 m, floor 5 km (never red below), **5-day TTL** with red→amber decay after day 3, and `safe_max_km_today = 1.10 × 30d max` (live: **5.54 km**).
3. **TRIMP scale fixed** — `strain > 5000` deleted; monotony now requires `monotony > 2.0 AND load_7d > 1.25 × 28d weekly avg` (live: 261 vs 148). TSB limits are **CTL-relative**: amber `−max(10, 0.35×CTL)`, red `−max(16, 0.50×CTL)`; CTL ramp `max(3, 0.12×CTL)`.
4. **Phase precedence + hysteresis** — `recovery → race_week → taper → peak → detraining → build → base → maintenance`, 3-day CTL slope smoothing, plus separate `taper_status` (on_track / under_tapered / over_tapered) instead of silently falling into maintenance.
5. **Heat-safe flags** — `no_easy_day` now counts days with ≥5 min HR-tracked running and >30% above LT1 in the last 7 days (2+ hard, 0 easy); LT1 comes from profile, not raw GAP.
6. **Backtest before UI** — done above; that's how the dead `strain>5000`, the over-strict 3-consecutive-day fatigue rule and the 0.85 detraining trigger got caught and retuned.

**Shipped**
- `hua-node/risk.js` + `risk.test.js` (**8/8 pass**), `backtest-risk.js`
- `GET /api/analytics/risk` (live: phase `recovery`, level `green`, 1 amber `deep_fatigue`, `safe_max_km_today 5.54`)
- Annotation drawer: **soreness 1–5** + **pain site** chips (knee/shin/achilles/plantar/hip/calf/other) → stored via existing `/api/workouts/annotate`
- Activity tab: **Risk & phase card** — phase pill, risk level, taper status, CTL/TSB, cited flags, safe-max-run line
- Builds: arm64 **26.5 MB**, tests 15/15, analyze clean

**Still open (honest):** no morning wellness check screen yet (soreness/pain is per-run), sleep/RHR/HRV flags are code-complete but have **zero data** until you wear the band overnight, and `gfxinfo` remains uncaptured (tablet unplugged). Next step when you're ready: morning check + injury log, or reconnect the tablet for the frame-time baseline.