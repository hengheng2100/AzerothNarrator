# Changelog · 更新日志

All notable changes to **AzerothNarrator** are documented in this file.

## [1.0.2] - 2026-12-12 — Hidden Journey Easter Eggs / 旅途隐藏彩蛋更新
- Added hidden bilingual tribute easter eggs (with new voiced audio in the `Core` voice packs) waiting to be discovered across Azeroth.
- Added an optional **Chinese All-in-One (`CN-AllInOne`)** community bundle containing the core addon, subtitles, and full Chinese voice packs in one archive.

## [1.0.1] - 2026-12-11 — UI & Minimap Polish / 界面与交互精修
- **Minimap Left-Click**: Clicking the minimap Candlelight icon while idle now opens the quick menu directly (toggles the storyteller card during playback).
- **Adventure Journal UI**: Streamlined the opt-in prompt and journal panel with cleaner, warmer tavern wording and a more compact layout.
- *(Voice packs are unchanged from v1.0.0 — only the ~0.9 MB core package needs updating.)*

## [1.0.0] - 2026-12-10 — Bilingual Launch / 双大陆中英双语首发版

### Highlights / 核心发布内容
- **Full Two-Continent Bilingual Coverage / 双大陆全 48 张地图双语满编**
  - **48 Zones** (Eastern Kingdoms 26 + Kalimdor 22), **256 Story Arcs**, **1,009 Narrative Nodes**, and **2,360 Original Scripts** (`1,180 zhCN` + `1,180 enUS`), including *WoW: Forever 1.60.1* original zones & questlines and 82+ Alliance/Horde dual-POV nodes.
  - Modular 3-tier pluggable architecture (`AzerothNarrator` + `AzerothNarrator_Lore` + hot-swappable `zhCN` / `enUS` voice packs) with live in-game language & UI switching.
- **Audio Production / 语音制作标准**
  - **Chinese (`zhCN`)**: 1,180 tracks (~10.9 hrs, 150.3 MB) synthesized with Apache-2.0 Qwen3-TTS-12Hz-1.7B Plan D (expressive fireside bard anchor, sentence-beat pacing, punctuation pauses), plus a custom 6/8 D-minor acoustic lute & cello hearth prologue.
  - **English (`enUS`)**: 1,180 tracks (~12.2 hrs, 152.2 MB) voiced by a warm female tavern storyteller with native English pacing.
- **Tavern Hearth UI & Immersion Engine / 酒馆暗金界面与沉浸调度**
  - Dark-oak & burnished-gold storyteller card with dynamic category emblems, ember-gold progress bar, smooth fade-in/out, and custom hand-painted `HearthChronicle.tga` minimap icon + zero-taint right-click quick menu.
  - 6-race starting-valley choreography (starter valley plays first; parent zone intro triggers when stepping out the valley gates), flight path mute & quiet landing, NPC quest/gossip dialog deferral, smart combat deferral, instance/portal queue pruning, and Alt-Tab background audio continuity.
- **Personal Adventure Chronicle (`Journey`) / 个人有声冒险书**
  - Opt-in only (zero listeners when disabled), 100% compliant with 1.60.1 / 12.0 client security (zero CLEU), capturing 60+ classic adventure milestones with an in-game Timeline view and Digest/Full JSON export.
