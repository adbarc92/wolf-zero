# Wolf Zero — Security & Threat Model

## Scope & Architecture

Wolf Zero is a **100% offline, single-binary Godot 4.6 game** (desktop + Android APK) with local-only keyboard, gamepad, and touch input. Per ADR 0003, all online co-op services, accounts, telemetry beacons, leaderboards-over-HTTP, and remote asset downloads are **out of scope and absent**.

## Trust Boundaries

| Boundary | Surface | Handling |
|---|---|---|
| **Local save file (`user://save_data.json`)** | Untrusted JSON on local disk (player could hand-edit save data). | Parsed via Godot `JSON.new().parse()`; merged strictly into allowlisted keys in `GameState.apply_save_dict()` (`_merge_dict` ignores unknown keys, casts scalar fields, validates `Array`/`Dictionary` types). No code execution (`ResourceLoader`, `Expression`, or `str_to_var` are never called on save data). |
| **Input & local co-op (P1 + P2)** | Local keyboard, gamepad, touch buttons (`project.godot`, `InputSystem`, `TouchControls`). | Bounded local actions only; no remote network input sockets. |
| **Build & Release Artifacts (Tier 2)** | Android release keystore, itch.io / store credentials, GitHub Actions secrets. | Never committed to git; `export_presets.cfg` uses debug export only. Any release signing, tag push, or store publish is **Tier 2 (owner-only)**. |
| **Vendored Assets & Addons** | `assets/samurai/`, `assets/environment/`, `assets/audio/`, `addons/gut/`. | Static PNG/OGG/WAV/GDScript assets; third-party licenses tracked in `assets/*/LICENSE.txt` and `MANIFEST.md`. |

## Non-Goals & Accepted Risks

- **Save-file tampering / anti-cheat:** Local save JSON (`user://save_data.json`) is intentionally unencrypted plain JSON. Editing local XP, unlocks, or Boss Gauntlet leaderboard scores affects only the player's own device — no anti-cheat, DRM, or obfuscation is required.
- **Network / TLS / Auth:** Wolf Zero makes **zero outbound network requests** at runtime. Adding any HTTP client, analytics beacon, or multiplayer socket requires a new ADR and security review.
- **Debug overlays:** `DebugOverlay` and `TouchControls.force_visible` are gated behind `OS.is_debug_build()`, so release exports strip them automatically.
