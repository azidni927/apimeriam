# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Stack

Static HTML/CSS/JS served directly from the existing Node.js server at `https://meriam.projectar.web.id/` (port `127.0.0.1:8770` behind Cloudflare Tunnel), linking directly to public GitHub Release `v1.0.0` binaries (`https://github.com/azidni927/apimeriam/releases/download/v1.0.0/meriam-api.apk` and `meriam-api.exe`) alongside live multiplayer API endpoints (`/health`, `/api/rooms`, `/ws`).

## Users

- **Players & friends (Android & Windows):** people receiving a link or QR/invite to download Meriam Api (`v1.0.0`), verify it is legitimate and active, install it on their phone or PC, and immediately jump into 1v1 online artillery duels or spectate live rooms.
- **Academic evaluators, classmates & community visitors:** lecturers, peers, and campus visitors from UIN evaluating the team's game engineering project, architecture, playable roster, arenas, and live multiplayer infrastructure.

## Product Purpose

Serve as the official company-profile-style showcase and public distribution portal for **Meriam Api**, a 2D turn-based tank artillery game built with Godot 4.7. Success means a first-time visitor immediately grasps what Meriam Api is, sees real game artwork and live multiplayer proof, trusts the UIN development team behind it, and downloads the Android APK or Windows EXE in one click without needing GitHub access.

## Positioning

Unlike single-player student demos or LAN-only prototypes that break outside local Wi-Fi, Meriam Api ships with a live, self-hosted WebSocket multiplayer relay (`wss://meriam.projectar.web.id/ws`) featuring 6-character room codes, public/private PIN lobbies, 1v1 tank draft pick, up to 5 live spectators per match, automatic host migration, and a live room browser backed directly by the same server hosting this portal.

## Operating Context

- Distributed publicly at `https://meriam.projectar.web.id/` via Cloudflare Tunnel.
- Binary builds (`meriam-api.apk` ~77.3 MB for Android ARM64/ARMv7, `meriam-api.exe` ~128.5 MB self-contained for Windows x64) are built via GitHub Actions (Godot 4.7.2-stable) and mirrored directly on the VPS for public download.
- Players install the APK directly (sideloading on Android) or run the portable `.exe` on Windows, then open Online Battle to see live rooms or create a 6-character code (`XXX-XXX`).

## Capabilities and Constraints

- **7 playable tanks:** Abram Green, Abram Red, Abram Blue, Challenger, Bronze Fang, Violet Titan, Teal Hover (120 base HP; online matches selectable at 200 / 250 / 300 HP).
- **5 battle arenas:** Alpine Valley, Burned City, Neon Harbor, Moonlit Hills, Sunset Coast.
- **Game modes:** Solo Roguelite Campaign (progressive upgrades + best run), Online 1v1 Duel (Draft Pick, Public/Private PIN, up to 5 live spectators, Host Migration), and LAN Wi-Fi fallback.
- **Live endpoints available on same origin:** `GET /health` (server uptime, active rooms, online clients) and `GET /api/rooms` (live list of active rooms with map, status, players, spectators, HP).
- **Development Team (AMBA — Aksi Menjaga Bumi Asri · UIN):** Arifian Ilham Nur R, Fiki Alif Maulana, Alfin Zidni Lutfika, Tengku Alfattir Hakim, Muhammad Afif Julian, Malek Mohamed.
- **Official Team Mascots:** `public/assets/mascot-amba.jpg` (Arya, Mika, Bima, Azka).

## Brand Commitments

- **Product name:** Meriam Api
- **Institutional identity:** UIN game development project team — includes the authentic `assets/logo_uin.png` emblem.
- **Authentic assets:** Must use real game artwork from `/opt/apimeriam/assets/` (`title_logo.png`, `menu_bg_main.png`, `logo_uin.png`, `app_icon.png`, all 7 `preview_tank_*.png`, and all 5 `maps/map_*.png`).
- **Language:** Indonesian (clear, confident, crisp — matching the in-game Indonesian UI copy like "ONLINE BATTLE", "BUAT ROOM", "GABUNG", "PETA").

## Evidence on Hand

- Live relay telemetry from `/health` and `/api/rooms` (real-time server status and active matches).
- Real release binaries from GitHub Release `v1.0.0`: `meriam-api.apk` (77,269,410 bytes) and `meriam-api.exe` (128,525,040 bytes).
- Real Godot 4.7 project art assets in `/opt/apimeriam/assets/`.
- Automated GitHub Actions CI/CD pipeline (`.github/workflows/build.yml`).
- **Absences (do not fabricate):** No player review counts, no Play Store ratings, no download counter claims, no invented press quotes or awards.

## Product Principles

1. **Immediate playable proof:** Put real game visuals, live server telemetry, and direct APK/EXE download actions upfront without marketing fluff.
2. **Zero-friction installation:** Make platform choice (Android APK vs Windows EXE) unmistakable, with clear file sizes, version (`v1.0.0`), and concise install steps.
3. **Credible studio & campus identity:** Present the UIN team profile and technical architecture (Godot 4.7 + custom WebSocket relay + GitHub Actions CI) with engineering pride, not generic corporate filler.
4. **Honest live data:** Show real server status and active rooms from `/health` and `/api/rooms`, including a graceful empty state when 0 rooms are open.

## Accessibility & Inclusion

- Semantic HTML, keyboard-navigable controls and tabs, visible focus states, WCAG AA contrast (`>= 4.5:1` body text, `>= 3:1` large text), reduced-motion support, and clean mobile responsiveness for Android visitors opening the link from WhatsApp/Telegram.
