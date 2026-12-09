# Design System — Meriam Api Official Portal

**Visual World:** Foundry Broadsheet — rhythmic alternation between matte cast-iron dark plates and raw sunlit specification-sheet ivory bands, bound by hairline steel/brass dividers, molten forge-amber primary actions, and artillery vermilion accents.

## Color Tokens

| Token | Hex | Role |
|---|---|---|
| `--iron-950` | `#111418` | Masthead, telemetry bar, release card, footer |
| `--iron-900` | `#16191D` | Primary dark band ground (Hero, Live Lobby, Install) |
| `--iron-850` | `#1D2127` | Elevated dark surfaces (room table, install steps) |
| `--iron-800` | `#252B33` | Secondary dark controls (Windows download button) |
| `--iron-border` | `#343C47` | Hairline dividers and plate borders on dark |
| `--iron-ink` | `#F4EFE6` | Primary text on dark (`~15:1` on `#16191D`) |
| `--iron-muted` | `#B6BFC9` | Secondary text on dark (`~9.5:1` on `#16191D`) |
| `--ivory-100` | `#F2ECE1` | Primary light specification band ground (Hangar, Profile) |
| `--ivory-150` | `#EBE3D3` | Subtle inset surface on ivory (range controls, architecture strip) |
| `--ivory-200` | `#E3D9C4` | Hairline row separators on ivory |
| `--ivory-border` | `#C4B89E` | Structural rules and frame borders on ivory |
| `--ivory-ink` | `#171A1E` | Primary ink on ivory (`~14.5:1` on `#F2ECE1`) |
| `--ivory-muted` | `#464E58` | Secondary ink on ivory (`~7.1:1` on `#F2ECE1`) |
| `--amber` | `#E69F2A` | Primary CTA fill (Android download, active filter/platform tab) |
| `--amber-ink` | `#14171A` | Ink on forge-amber (`~9.2:1`) |
| `--vermilion` | `#C84630` | Range fire button fill and active map indicator |
| `--vermilion-ink` | `#9E2C1B` | High-contrast vermilion text on ivory (`>5.7:1`) |
| `--signal-green` | `#38A86C` | Live relay online indicator dot |

## Typography

- **Display:** `Barlow Condensed` (`600`, `700`, `800`, self-hosted WOFF2) — headlines, masthead wordmark, CTA titles, tank/arena names.
- **Body:** `Archivo` (`400`, `500`, `600`, `700`, self-hosted WOFF2) — prose, specifications, navigation, install steps (`16px` base, `1.6` line-height, `58–64ch` measure).
- **Telemetry / Data:** `JetBrains Mono` (`500`, `600`, self-hosted WOFF2, `tabular-nums`) — strictly for live room codes (`XXX-XXX`), server uptime, file sizes, version strings, HP values, and elevation/power readouts.

## Layout & Rhythm

- Alternating dark cast-iron (`band-dark`) and sunlit ivory (`band-ivory`) sections with `1px` full-width horizon dividers.
- Max container width `1180px`, generous section vertical padding (`clamp(52px, 6.5vw, 88px)`).
- Asymmetric 2-column desktop splits (`hero-grid`, `hangar-workbench`, `profile-grid`, `install-grid`) collapsing cleanly at `1040px`, `760px`, and `480px`.

## Components & Signature Interactions

- **Dual-Platform Download Dock:** High-contrast forge-amber primary Android APK button paired with steel-plated Windows EXE secondary button, linking directly to GitHub Release `v1.0.0`.
- **Ballistic Hangar Workbench:** Live `<canvas>` rangefinder over all 5 real arena backdrops with all 7 pixel-crisp tank sprites (`image-rendering: pixelated`), angle/power sliders, pointer drag-to-aim, animated parabolic shell arc, and target hit verification.
- **Live Multiplayer Lobby Radar:** Same-origin polling of `/health` and `/api/rooms` with live filter tabs, 1-click room code copy + toast confirmation, and an honest empty state.
