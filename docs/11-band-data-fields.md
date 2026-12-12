# Band data fields — decoded from the wire

Everything below was read live from the Band 11 Pro (`D8:CC:98:E7:18:77`,
firmware 868) with the Diagnostics → **Dump workout protocol data** action.
No field is listed unless it was actually seen in a packet or the file it
names was actually downloaded.

## `17/08` workout summary (TLV, big-endian payload)

Verified across two workouts (Dec 8: 6020 m / 2594 s; Dec 11: 5100 m / 2826 s).

| Tag | Size | Meaning | Evidence |
|-----|------|---------|----------|
| `0x06` | u32 | calories (kcal) | 399 / 339 — matches stored kcal |
| `0x07` | u32 | distance (m) | 6020 / 5100 — matches stored distance |
| `0x08` | u32 | step count | 6775 / 7450 |
| `0x09` | u32 | duration (s) | 2594 / 2826 — equals `0x12` |
| `0x0A` | u16 | workout type / subtype | 23 / 18 |
| `0x0C` | 2×u8 | min HR, max HR | 102/190 and 98/183 |
| `0x0D` | u32 | training load | 200 / 65 |
| `0x0E` | u32 | aerobic TE | 34 / 26 |
| `0x0F` | u32 | anaerobic TE | 16 / 0 |
| `0x10` | u32 | total energy (kJ) | 746 749 / 754 194 |
| `0x11` | u16 | recovery time (s) | 2340 / 780 |
| `0x12` | u32 | duration (s), duplicate of `0x09` | same values |
| `0x14` | u8 | flags | 1 |
| `0x20` | u8 | effort score | 39 / 6 |
| `0x21`,`0x22`,`0x23` | u32/u32/u8 | zero on both runs | 0 |
| `0x24` | u8 | flags | 0 / 1 |
| `0x48`–`0x4F` | mixed | zero on both runs | 0 |
| `0x50`–`0x55` | 6×u16 | zone bounds. Dec 8 run: 114/135/150/165/180/190 (HR, from the old `07/28` bpm push). Dec 11 run: 549/462/419/403/354/328 (s/km, from the current pace-zone push) | direct |
| `0x56`–`0x5A` | 5×u16 | seconds spent in each zone | 0 on both runs |
| `0x5D` | u8 | trailer | 1 |
| `0x63` | u32 | zero on both runs | 0 |
| `0x66` | 25×u8 | recovery-HR array (be be bd …) | present on both |
| `0xE7` | block | vendor key/value: sub-tag `0x68` = 4-byte Huawei id, `0x69` = ASCII value | see below |

Vendor (`0xE7`) ids seen, values differ per run (`…ca4d` = `"0"`, `…ca43` =
`"304"` / `"325"`, `…ca4a` = `"50.010010"` / `"51.940010"`, `…ca4b` =
`"10.000000"` / `"9.600000"`, `…ca35` = `"1"`, `…caaf` = `"345000"` /
`"281000"`). Their semantics are not yet certain, so nothing in the app
depends on them.

**Elevation gain (`0x0B`) is absent from both workouts.** That is why
`elevationGain` is null: the band did not record it, it is not a parse gap.

## `17/0A` sample series (page = 5 s × 35 records)

Outer bitmap on both runs: `0x47` = bit0 HR, bit1 speed, bit2 stepRate,
bit6 "inner block present".

| Bit | Field | Seen? | Note |
|-----|-------|-------|------|
| 0 | HR u8 | yes, 35/35 per page | |
| 1 | speed u16 | yes, 35/35 | decimetres per second (16–26 → 1.6–2.6 m/s) |
| 2 | stepRate u8 | yes, 35/35 | **this is cadence in steps/min** |
| 3 | cadence | no | |
| 4 | stride | no | |
| 5 | altitude | no | |
| 6 | inner block | yes | |

Inner bitmap `0xf7f4` (bits 2,4–15 set, bits 0,1,3 clear):

| Bit | Field | Seen? | Note |
|-----|-------|-------|------|
| 0 | cadence | no | firmware never sets it |
| 1 | stride | no | derived instead |
| 2 | ground contact ms | yes | 327 ms avg (226–355) |
| 4 | vertical oscillation | yes but always 0 | treat as not measured |
| 5–8 | landing fore/mid/back %, eversion | yes but always 0 | treat as not measured |

Derived (documented in `workout_packets.dart`, both peer-reviewed formula-free
unit conversions):

```
cadenceSpm = innerCadence ?? stepRate
speedMps   = speedRaw / 10
strideMm   = stepLength_raw ?? round(speedMps / (cadenceSpm / 60) * 1000)
```

## `2C` PDR file

`<number>_pdr.bin` downloads 16 352 bytes for both runs: a 32-byte header
(`00 00 00 00 00 00 3f c0 | 00 01 | 00 07 | 00 02 …`; the u16 at offset 6 is
16 320 for the Dec 8 run), then 6-byte records. The first u32 of the body is
the workout start epoch (+1 s), and the record count matches the run duration
at ~1 Hz (2 720 records / 2 594 s), so this is a per-second dead-reckoning
stream. Individual record semantics are **not** decoded; nothing in the app
reads it. Skipping it is why no fake stride/altitude ever appeared.
 **not** provide (verified, not assumed)

- Elevation/altitude for these runs (`17/0A` bit 5 clear, `17/08` `0x0B` absent).
- Landing percentages and eversion: fields exist but are always zero.
- Vertical oscillation: field exists but always zero.
- HRV: the band rejects `rrisqi_data.bin` with error `0x23281`.

## Where this is verified

- App: `flutter analyze` 0/0, `flutter test` 41 pass.
- Protocol: `dart test` 49 pass.
- Server: both runs now carry `spd`, `cadence`, `stride_mm` and `gct_ms`
  per point (`health-store` read-back), and `/api/analytics/run/<id>` returns
  `cadence_spm`/`stride_mm` in `scrub_series.points`.
- On device: Dec 8 run shows Cadence 157 spm / Stride 0.93 m / Contact 302 ms;
  Dec 11 run shows 158 spm / 0.70 m / 327 ms. Chart lanes re-scale on toggle.
