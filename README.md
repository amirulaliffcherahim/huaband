# HuaBand

Local-first open-source Android companion app and Dart protocol library for **HUAWEI Band 11 Pro (`CDY-B49`, HarmonyOS 6)** — built to replace Huawei Health without Huawei Cloud, HMS, or subscriptions.

Companion server repository: **[huanode](https://github.com/amirulaliffcherahim/huanode)** (self-hosted health store, readiness analytics, RTCM 3.3 GNSS ephemeris, PGNSS, and Strava history API).

---

## Architecture

```
HUAWEI Band 11 Pro (CDY-B49 / HarmonyOS 6)
   │  BLE GATT 0xFE86 (discovery) + RFCOMM SPP 82ff3820-8411-400c-b85a-55bdb32cf060
   ▼
HuaBand Flutter App (app/ + packages/huawei_protocol/)
   ├── RfcommBridge + BandLinkService (persistent Android foreground service)
   ├── HandshakeMachine (HiChain v3 op=1 bind / op=2 resume + AES-256-GCM)
   ├── DataSyncClient & FileDownloadClient (07/* totals/samples/sleep, 17/* workouts, 2C/* sequences)
   ├── AgnssManager (1F/* + 1C/* single-file RTCM 3.3 + 6-file PGNSS)
   ├── WatchfaceUploader (28/02..07 + 27/03 + 27/05)
   └── WeekCache (7-day SQLite) + HealthApi
   │  HTTPS + API token header (x-huaband-token)
   ▼
huanode (https://github.com/amirulaliffcherahim/huanode)
   ├── Encrypted-at-rest health JSONL store + Readiness/ACWR analytics
   ├── Live IGS RINEX -> RTCM 3.3 AGNSS + PGNSS endpoints
   └── Optional Strava history API (PostgreSQL or JSON snapshot)
```

---

## Key Protocol Findings (Band 11 Pro / HarmonyOS 6)

Documented from controlled HCI snoop (`btsnoop_hci.log`) captures on owned hardware:

### 1. Transport & Framing
- **RFCOMM SPP** (`82ff3820-8411-400c-b85a-55bdb32cf060`) carries all post-discovery traffic.
- Frame format: `0x5A | len16_be | slice_flag | sId | cId | <TLV or raw> | CRC-16/XMODEM`.
- Post-auth TLVs wrap in `7C=01 | 7D=<16B IV> | 7E=<AES-256-GCM ciphertext+tag>`.
- Raw binary channels (`1C/05`, `2C/05`, `28/06`) bypass TLV wrapping inside the frame body.

### 2. HiChain v3 Authentication & Resume Key
- First bind (`01/2C` PIN → `01/28 op=1`) derives `sessionKey`, exchanges encrypted challenge, and yields **`authToken`**.
- **Critical finding:** `authToken` (not `finalKey`) is the persistent resume key for `op=2` (`psk2 = HMAC(authToken, seed2)` → `finalKey`). Persisting `finalKey` causes every cold start to fail with `0x8080`.
- Stored as a versioned JSON `BandAuthRecord` in Android Keystore (`flutter_secure_storage`) only after both `op=1` and `op=2` succeed.
- On stale-key rejection (`StaleAuthKeyException`), the band goes silent if retried in the same socket; recovery closes RFCOMM and opens a fresh session for PIN bind.

### 3. GNSS / AGNSS & 7-Day PGNSS (`1F/*`, `1C/*`, `18/*`)
- Sending `18/04` (`01=0f | 02=00`) + `18/01` (`81=`) on connect prompts the band to initiate `1F/01` within ~0.5 s.
- Band runs **two ephemeris passes**:
  1. **Pass 1 — Real-time AGNSS (`HW_AGNSS_RTCM_33`, ~7.4 KB, valid ~3 h):** plain standard RTCM 3.3 (`0xD3` preamble, GPS/GLONASS/Galileo/BDS), generated live by `huanode` from public IGS broadcast RINEX.
  2. **Pass 2 — 7-day Predicted PGNSS (`HW_EEV2/HW_PGNSS_PRED`, 6 files, ~799 KB):** `HW_PGNSS_{GLONASS,GPS,BDS,GALILEO,QZS,EXTRA}`, offered as a semicolon-separated list in `1C/01` and pulled sequentially via `1C/02..06`.
     - File structure (unencrypted, unsigned): 12-byte little-endian index table × 84 slots (2-hour spacing = 7 days): `<u32 gps_sec, u32 offset, u32 length>`, followed by `u32 sat_count` and fixed-size predicted ephemeris records.
     - Integrity check (`1C/03`): CRC-16/XMODEM (`poly 0x1021, init 0x0000`).
- During workouts, band sends `18/02` (phone-assisted GPS start/stop), `18/06` (GPS status query), and `18/08` (live GPS heartbeat, ACK `0x000186A0`).

### 4. Weather (`0F/*`)
- On connect: send `0F/09` (`01=03`), `0F/05` (`01=00` for °C), and `0F/0C` (`81={02=01}` push enable).
- Pair `0F/04` ACK with `0F/0C`.
- Band-initiated `0F/03` (`01=0001`) requests an immediate weather refresh (ACK `0F/03` + push `0F/05`, `0F/0C`, `0F/01`, `0F/04`, `0F/08`).

### 5. Watchfaces (`27/*`, `28/*`)
- Activate / delete (`27/03`) uses **top-level TLV tags** (no `0x81` wrapper): `01=<id> | 02=<version> | 03=<op>` (`01`=activate, `02`=delete; optional `05=<width> | 06=<height>`).
- Band sends `27/05` status notifications (`03=02` installed, `03=01` active); app ACKs `27/05` echoing `01`, `02`, `7F=000186A0`.
- Upload (`28/02..07`): `28/02` file info (`type=0x01`), `28/03` raw 32-byte SHA-256, `28/04` consult (`09=01` unencrypted chunks), `28/05`/`28/06` (`[fileId u8][chunkIdx u8][offset u32 BE][data]`), `28/07` result (`status=1`).

### 6. Health, Workouts, Running Plans & Notifications
- `07/02`: Athlete profile push (height, weight, age, gender, stride).
- `07/03`, `07/0A`/`07/0B`, `07/0C`/`07/0D`: Today totals, minute samples, sleep frames.
- `2C/01..06`: Binary sequence downloads — `sequence_data` (`type=0x16`, `dictId` `700004`, `700013` sleep stages, `700021`), `rrisqi_data.bin` (`0x10`), `<n>_gps.bin` (`0x11`), `<n>_pdr.bin` (`0x12`).
- `02/05`, `02/02`, `02/04` (`81={02=01,03=01}`): Enable notification delivery on connect; `02/01` pushes notifications/calls.
- Running plan pushes observed via `28/02..07` (`*planInfo.bin`, `type=0x07`) + `35/03` + `37/03` (`hw.sport.config`).

---

## Features

- **5-tab calm UI** (Activity, Data, customizable Dashboard, Settings, Connection) with light/dark themes, frosted overlays, and chart-first metric views.
- **Persistent companion link** (`BandLinkService` foreground service + `RfcommBridge` mutex).
- **Full GNSS assist** (RTCM 3.3 AGNSS + 6-file PGNSS + phone-assisted GPS).
- **Weather** (Open-Meteo, data.gov.my, MET Malaysia) with band-initiated `0F/03` refresh.
- **Watchfaces** (list, activate, delete, `.hwt` upload & auto-activate).
- **Alarms, Health & Device toggles, HR zones, Notifications, Find Phone**.
- **Strava history integration** via [huanode](https://github.com/amirulaliffcherahim/huanode) (displays historical runs, PRs, gear, laps alongside band workouts with zero ID collisions; syncs athlete weight/sex to band via `07/02`; all OAuth tokens stay server-side).

---

## Setup & Development

### Prerequisites
- Flutter 3.x / Dart 3.x
- Android SDK (tested on Android 16)
- Optional companion server: **[huanode](https://github.com/amirulaliffcherahim/huanode)**

### Run Tests
```bash
cd packages/huawei_protocol
dart test

cd ../../app
flutter analyze
flutter test
```

### Build & Install
```bash
cd app
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Configure your `huanode` endpoint URL and API token in the app's **Connection → Server endpoint** card. No server URLs or credentials are bundled in this repository.
