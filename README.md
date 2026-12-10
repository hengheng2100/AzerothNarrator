# AzerothNarrator · 艾泽拉斯叙事助手

<p align="center">
  <strong>A spoiler-safe, faction-aware bilingual fireside storyteller & personal adventure chronicle for <em>World of Warcraft: Forever (1.60.1)</em>.</strong>
</p>

<p align="center">
  <a href="README_zhCN.md"><strong>🇨🇳 简体中文说明</strong></a> ·
  <a href="https://github.com/hengheng2100/AzerothNarrator/releases"><strong>📦 Download Releases</strong></a> ·
  <a href="CHANGELOG.md"><strong>📜 Changelog</strong></a> ·
  <a href="https://github.com/hengheng2100/AzerothNarrator/issues"><strong>🐛 Report Lore / Bug</strong></a>
</p>

<p align="center">
  <img alt="WoW Forever 1.60.1" src="https://img.shields.io/badge/WoW%3A%20Forever-1.60.1%20(Interface%2016001)-e6b34d?style=flat-square" />
  <img alt="Voiced Tales" src="https://img.shields.io/badge/Voiced%20Tales-2%2C360%20(zhCN%20%2B%20enUS)-8b5a2b?style=flat-square" />
  <img alt="Zones Covered" src="https://img.shields.io/badge/Zones-48%20Zones%20%7C%20256%20Arcs-3b6e8c?style=flat-square" />
  <img alt="Pure Lua" src="https://img.shields.io/badge/100%25%20Pure%20Lua-Zero%20External%20App-2e7d32?style=flat-square" />
  <img alt="License" src="https://img.shields.io/badge/License-MIT%20%2F%20CC%20BY--NC--SA%204.0-555555?style=flat-square" />
</p>

---

> *"Pull up a chair by the hearth, adventurer. Along these roads I'll walk with you across the wilds and battlefields of Azeroth, telling the grudges and forgotten oaths that never made it onto the parchment..."*

**AzerothNarrator** is **not** a robotic quest-text reader. It is an original, **spoiler-safe**, **Alliance & Horde POV-aware** audio storytelling companion that weaves Azeroth's **48 zones**, **256 story arcs**, and **1,009 lore moments** into your leveling and exploration journey — fully voiced in both **English (`enUS`)** and **Simplified Chinese (`zhCN`)**.

---

## ✨ Key Features

- **🗺️ Complete Two-Continent Coverage (48 Zones · 1,009 Nodes · 2,360 Scripts)**
  - Covers every zone across **Eastern Kingdoms (26 zones)** and **Kalimdor (22 zones)** — including *WoW: Forever 1.60.1* original zones & questlines — with exact `1,180 enUS` + `1,180 zhCN` script symmetry (~23 hours of original storytelling).
- **🛡️ Strictly Spoiler-Safe & Faction-Aware**
  - Every narration is locked strictly to the *WoW: Forever 1.60.1* timeline — zero future-expansion spoilers.
  - 82+ pivotal zones, landmarks, and dungeons feature dedicated **Alliance** and **Horde** perspectives.
- **🎙️ Modular Pluggable Voice Packs (Hot-Swappable In-Game)**
  - **English (`enUS`)**: Warm female tavern storyteller (`1,180` tracks · ~12.2 hours · `152 MB`).
  - **Chinese (`zhCN`)**: Fireside bard storyteller (`1,180` tracks · ~10.9 hours · `150 MB`), including a custom acoustic lute & cello hearth prologue.
  - Switch language, subtitles, UI menus, and voice packs live inside the game via the minimap quick menu or `/azn locale` — zero relog required.
  - Works out of the box even without voice packs installed (automatic fallback to WoW's native TTS engine).
- **🧭 Immersive Pacing & Zero-Interference Scheduling**
  - **Racial Starting-Valley Choreography**: Inside all 6 starting valleys, plays only the starting valley tale after Blizzard's intro cinematic & hearth prologue, deferring the grand parent zone intro until you step out the gates into the open world.
  - **Flight Path Quiet Mode**: Automatically silences flyover zones while on a taxi/gryphon/wyvern (without consuming one-time plays) and stays quiet on landing until you walk or ride out into the wilds.
  - **Dialog & Combat Respect**: Pauses new auto-narrations while reading NPC Quest/Gossip frames, defers cleanly in combat, prunes stale queues on hearthstone/portal/instance transitions, and keeps audio alive when Alt-Tabbed.
- **🕯️ Tavern Hearth & Gold Filigree UI**
  - Custom hand-painted **Candlelight Chronicle** minimap icon, warm dark-oak storyteller card with dynamic category emblems, bottom ember-gold progress bar, smooth fade-in/out, and a zero-taint right-click quick menu.
- **📖 Opt-In Personal Adventure Chronicle (`Journey`)**
  - **Disabled by default** until you explicitly opt in (`/azn journey` or minimap menu) — zero background listeners when off, **zero CLEU** (100% compatible with 1.60.1 / 12.0 client security).
  - Quietly chronicles 60+ classic adventure milestones (first zone visits, level-ups, nemesis & revenge, hearthstone homes, rare kills, dungeon keys, 100/1 rolls, weapon farewells, Lv 60 coronation, personal notes `/azn note`, chapter bookmarks `/azn chapter`) with an in-game Timeline view and 1-click **Digest / Full JSON export** (with optional friend-name anonymization).
- **✅ 100% Pure Lua & Fully Compliant**
  - Zero external executables, zero memory reading, zero screen scraping, zero Blizzard original quest texts.

---

## 📦 Modular Architecture & Installation

AzerothNarrator uses a **3-tier modular layout** so code updates are tiny (~0.8 MB) and you only download the voice language(s) you want:

1. **`AzerothNarrator-v1.0.0.zip` (Required · ~0.8 MB)** — Core engine (`AzerothNarrator/`) + bilingual story & subtitle data (`AzerothNarrator_Lore/`).
2. **`AzerothNarrator-Voice-enUS-v1.0.0.zip` (Optional · ~151 MB)** — Full English voice packs (`Core` + `EK` + `Kalimdor`).
3. **`AzerothNarrator-Voice-zhCN-v1.0.0.zip` (Optional · ~149 MB)** — Full Simplified Chinese voice packs (`Core` + `EK` + `Kalimdor`).

### Step-by-Step Installation
1. Download the **Core package** (and your preferred **Voice Pack**) from [GitHub Releases](https://github.com/hengheng2100/AzerothNarrator/releases) or your addon manager (CurseForge / Wago).
2. Extract all folders directly into your WoW: Forever AddOns folder:
   ```text
   <WoW Directory>\_forever_\Interface\AddOns\
     ├── AzerothNarrator\
     ├── AzerothNarrator_Lore\
     ├── AzerothNarrator_Voice_enUS_Tavern_Core\      (if using English voice)
     ├── AzerothNarrator_Voice_enUS_Tavern_EK\
     ├── AzerothNarrator_Voice_enUS_Tavern_Kalimdor\
     ├── AzerothNarrator_Voice_zhCN_Tavern_Core\      (if using Chinese voice)
     ├── AzerothNarrator_Voice_zhCN_Tavern_EK\
     └── AzerothNarrator_Voice_zhCN_Tavern_Kalimdor\
   ```
3. **⚠️ IMPORTANT — Completely restart your WoW client** (do **not** just `/reload`): World of Warcraft only indexes newly added `.ogg` audio files and `.tga` textures on a cold client start.
4. On the Character Selection screen, click **AddOns** and ensure `AzerothNarrator`, `AzerothNarrator_Lore`, and your chosen Voice Pack volumes are enabled.

---

## 🎮 Controls & Slash Commands

- **Minimap Candlelight Button**:
  - **Left-Click**: Show / Hide Storyteller Card
  - **Right-Click**: Open Quick Menu (Enable/Disable, Replay, Tell Current Zone, Skip, Stop, Subtitles, Flight Mute, Dialog Pause, Background Sound, Audio Channel, Combat Mode, Voice Pack, Language, Personal Chronicle, Reset Position)
  - **Drag**: Orbit freely around the minimap rim

| Command | Description |
|---|---|
| `/azn` or `/azn help` | Show all available commands |
| `/azn welcome` | Replay the hearth prologue |
| `/azn here` | Tell the story of your current zone/subzone |
| `/azn replay` / `skip` / `stop` | Replay / Skip current / Stop & clear queue |
| `/azn locale [auto\|enUS\|zhCN]` | Switch narration & UI language live |
| `/azn voicepack [id\|auto]` | List or switch installed voice packs |
| `/azn channel [Dialog\|Master\|SFX]` | Switch audio channel (try `Master` if voice feels quiet) |
| `/azn flight [on\|off]` | Toggle flight path mute & quiet landing (default: ON) |
| `/azn dialog [on\|off]` | Pause new narrations while NPC Quest/Gossip frames are open |
| `/azn combat [defer\|pause\|ignore]` | Configure in-combat playback behavior |
| `/azn bg [on\|off]` | Keep narration playing when Alt-Tabbed |
| `/azn flag [note]` | Log a lore error, spoiler, or typo to SavedVariables |
| `/azn journey` / `/azn export` | Open Personal Adventure Chronicle / Export JSON |
| `/azn note <text>` / `/azn chapter <title>` | Add a personal journal note or chapter bookmark |
| `/azn icon [1-8]` / `/azn resetpos` | Switch minimap icon / Reset card position above chat |
| `/azn status` | Print current engine, voice packs, and playback stats |

---

## ❓ FAQ

- **Q: I see subtitles, why is there no voice audio?**
  - Make sure you downloaded the matching Voice Pack (`enUS` or `zhCN`), checked all 3 volumes (`Core`, `EK`, `Kalimdor`) in the AddOns list, and **completely restarted the WoW client** after extracting the `.ogg` files.
- **Q: The narrator's voice feels a bit quiet compared to game music.**
  - Run `/azn channel Master` (or switch Channel to `Master` in the minimap right-click menu) so narration bypasses a low Dialog volume slider.
- **Q: I spotted a lore inaccuracy, pronunciation slip, or spoiler!**
  - Click **Flag** on the storyteller card (or type `/azn flag <details>`) and open a [Lore / Bug Issue](https://github.com/hengheng2100/AzerothNarrator/issues) — every report helps polish the chronicle!

---

## ⚖️ License & Compliance

- **Code** (`AzerothNarrator/*.lua`): Licensed under the **MIT License**.
- **Original Lore Scripts, Hand-Painted Art & Voice Packs** (`AzerothNarrator_Lore/`, `Textures/`, `Voice_*`): Licensed under **CC BY-NC-SA 4.0** (Attribution-NonCommercial-ShareAlike).
- **Zero Blizzard Copyrighted Text**: All narration scripts are 100% original creative commentary; no Blizzard quest texts or GPL quest databases are included.
- **Voice Synthesis Ethics**: Generated using Apache-2.0 **Qwen3-TTS-12Hz-1.7B** with synthetic / explicitly authorized voice anchors only. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- *World of Warcraft and Azeroth are trademarks or registered trademarks of Blizzard Entertainment, Inc. This is an unofficial fan-made addon.*
