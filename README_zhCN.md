# 艾泽拉斯叙事助手 · AzerothNarrator

<p align="center">
  <strong>专为《魔兽世界：无限》（WoW: Forever 1.60.1）打造的防剧透、双阵营视角、中英双语炉火说书人与个人冒险书插件。</strong>
</p>

<p align="center">
  <a href="README.md"><strong>🌐 English README</strong></a> ·
  <a href="https://github.com/hengheng2100/AzerothNarrator/releases"><strong>📦 下载发布包</strong></a> ·
  <a href="CHANGELOG.md"><strong>📜 更新日志</strong></a> ·
  <a href="https://github.com/hengheng2100/AzerothNarrator/issues"><strong>🐛 剧情勘误与反馈</strong></a>
</p>

<p align="center">
  <img alt="WoW Forever 1.60.1" src="https://img.shields.io/badge/魔兽世界：无限-1.60.1%20(Interface%2016001)-e6b34d?style=flat-square" />
  <img alt="Voiced Tales" src="https://img.shields.io/badge/全配音故事-2%2C360%20条%20(中英双语)-8b5a2b?style=flat-square" />
  <img alt="Zones Covered" src="https://img.shields.io/badge/覆盖范围-双大陆%2048%20张地图%20%7C%20256%20条故事线-3b6e8c?style=flat-square" />
  <img alt="Pure Lua" src="https://img.shields.io/badge/100%25%20纯%20Lua-零外部程序-2e7d32?style=flat-square" />
</p>

---

> *“坐下来暖暖身子吧，冒险者。这一路上，我会陪你穿过艾泽拉斯的荒野与战场，替你讲讲那些羊皮卷背后、没来得及写完的恩怨……”*

**艾泽拉斯叙事助手（AzerothNarrator）** 不是“照本宣科朗读任务原文”的机械朗读器，而是一位陪你走过艾泽拉斯的**炉火说书人**：当你踏入一片陌生森林、走近一座古老哨塔、接下或完成一条关键任务线时，它会用充满酒馆烟火气与史诗感的声音，为你娓娓道来这片土地的过往与恩怨。

---

## ✨ 核心亮点

- **🗺️ 双大陆全 48 张地图满编覆盖（1,009 节点 · 2,360 条双语配音）**
  - 完整覆盖 **东部王国（26 张地图）** 与 **卡利姆多（22 张地图）**，包含《魔兽世界：无限》1.60.1 原创区域与专属任务线；
  - **中文男声炉火说书（1,180 条 · 约 10.9 小时）** 与 **英文女声酒馆叙事（1,180 条 · 约 12.2 小时）** 精确对称，游戏内可实时一键切换语音、字幕与界面语言。
- **🛡️ 四层防吃书审校 · 绝不剧透 · 联盟/部落双视角**
  - 严格锚定 1.60.1 当前时间线，绝不剧透后续资料片剧情；
  - 82+ 关键地图、城镇与地下城分别撰写了**联盟**与**部落**独立视角，同一座城池、两段截然不同的家国记忆。
- **🧭 懂游戏节奏的沉浸式智能调度**
  - **六大种族出生谷专属编排**：1~5 级在新手村内只讲新手村专属故事，等你真正跨出山谷大门、大世界在眼前展开的那一刻，才宏大响起整片大区的开篇总览；
  - **航线飞行静默 & 落地不急播**：坐鸟飞越途经地图全程安静（绝不刷屏、也不消耗「仅播一次」记录），落地修装备/交任务不打扰，等你骑马或徒步走出落脚城镇再自然开讲；
  - **对话防撞车 & 进战柔顺退让**：打开 NPC 任务/对话面板时暂缓开播；进战默认播完当前、队列脱战续播；炉石/传送/进本自动清理旧区域残留队列；切出游戏窗口自动保持音频不断线。
- **🕯️ 酒馆暗金 · 炉火说书卡 & 手绘烛光古卷图标**
  - 原创手绘油画风「烛光故事集」小地图图标、深胡桃木暗金说书卡、动态故事徽章、底部鎏金进度条、丝滑淡入淡出，右键小地图图标即可一站掌控全部设置。
- **📖 个人有声冒险书（默认关闭，需玩家显式授权开启）**
  - 零 `CLEU` 事件、100% 兼容 1.60.1 内核；未授权时零事件监听、零性能开销；
  - 开启后自动在后台记录 60+ 项经典冒险高光（初入地图、升级耗时、宿敌与复仇、炉石迁徙、稀有击杀、100/1 点掷骰、告别旧兵器、60 级满级加冕、亲笔手记 `/azn note` 与分章书签 `/azn chapter`），内置「回忆时间轴」并支持一键导出精华/完整 JSON（含队友隐私脱敏）。
- **✅ 100% 纯 Lua 插件 · 绝对合规**
  - 零外部常驻软件、零内存读取、零截屏识别、不夹带暴雪原版任务正文，中文语音基于 100% Apache-2.0 的 Qwen3-TTS 离线合成，无真人侵权风险。

---

## 📦 模块化分包与安装教程

采用 **「1 个超轻量主包 + 按需下载语言语音包」** 的三件套设计：以后更新插件逻辑只需更新不到 1 MB 的主包，无需重复下载语音！

| 下载包 | 体积（约） | 说明 |
|---|---:|---|
| **① 主插件包（必装）** `AzerothNarrator-v1.0.0.zip` | **~0.8 MB** | 核心调度引擎 + 双语字幕故事包（不装语音包也可自动调用系统 TTS 兜底） |
| **② 中文语音包（推荐）** `AzerothNarrator-Voice-zhCN-v1.0.0.zip` | **~149 MB** | 中文炉火说书人全套音频（`Core` 序幕 + `EK` 东部王国 + `Kalimdor` 卡利姆多） |
| **③ 英文语音包（可选）** `AzerothNarrator-Voice-enUS-v1.0.0.zip` | **~151 MB** | 英文女声酒馆叙事全套音频（`Core` + `EK` + `Kalimdor`） |

### 安装步骤（3 步搞定）
1. 前往 [GitHub Releases](https://github.com/hengheng2100/AzerothNarrator/releases)（或黑盒工坊 / 新手盒子 / CurseForge）下载 **① 主插件包** 与 **② 中文语音包**（如需双语体验可再下 ③）。
2. 将压缩包内的所有文件夹解压至魔兽插件目录：
   ```text
   <魔兽目录>\_forever_\Interface\AddOns\
     ├── AzerothNarrator\
     ├── AzerothNarrator_Lore\
     ├── AzerothNarrator_Voice_zhCN_Tavern_Core\
     ├── AzerothNarrator_Voice_zhCN_Tavern_EK\
     └── AzerothNarrator_Voice_zhCN_Tavern_Kalimdor\
   ```
3. **⚠️ 必看：首次安装或新增语音包后，请彻底重启魔兽客户端**（不要只输入 `/reload`！魔兽仅在冷启动时扫描新加入的 `.ogg` 音频与 `.tga` 贴图）。
4. 在角色选择界面左下角点击「插件」，确认勾选 `艾泽拉斯叙事助手`、`故事与字幕数据包` 以及对应的 `Core / 东部王国 / 卡利姆多` 语音分卷即可进入艾泽拉斯！

---

## 🎮 常用操作与命令速查

点击小地图外缘的**烛光古卷图标**即可控制绝大多数功能（左键开关说书卡 / 右键打开暗金快捷菜单 / 拖动移动位置），也支持 `/azn`（或 `/叙事`）命令行：

| 命令 | 说明 |
|---|---|
| `/azn` | 查看全部帮助命令 |
| `/azn welcome` | 重听炉火开场序幕（带鲁特琴配乐） |
| `/azn here` | 立即讲述当前所在地区/子区域故事 |
| `/azn replay` / `skip` / `stop` | 重播 / 跳过当前 / 停止并清空队列 |
| `/azn channel Master` | 切换音频声道（觉得人声偏小强烈建议切 `Master`） |
| `/azn locale [auto\|zhCN\|enUS]` | 实时切换中文 / 英文叙事与界面 |
| `/azn voicepack` | 查看或切换已安装的语音包 |
| `/azn flight [on\|off]` | 开关飞行静默与航线落地不急播（默认开启） |
| `/azn dialog [on\|off]` | 开关 NPC 对话/任务面板期间暂缓旁白（默认开启） |
| `/azn combat [defer\|pause\|ignore]` | 设置进战策略（默认 `defer` 播完当前、队列脱战播） |
| `/azn bg [on\|off]` | 开关切出游戏窗口不断音（默认开启） |
| `/azn flag [备注]` | 发现吃书、错字或剧透？一键记录，欢迎回传纠错 |
| `/azn journey` / `/azn export` | 打开「个人冒险书」时间轴 / 导出 JSON |
| `/azn note <内容>` / `/azn chapter <章名>` | 写下亲笔旅途手记 / 新建冒险书分章书签 |
| `/azn icon [1~8]` / `/azn resetpos` | 切换 8 套小地图图标 / 重置说书框到聊天框上方 |

---

## ❓ 常见问题（FAQ）

- **Q：进游戏能看到字幕，但没有听到语音？**
  - 请确认：① 已解压对应的语音包文件夹到 `Interface\AddOns\`；② 角色选择界面已勾选 `Core / EK / Kalimdor` 语音分卷；③ 解压后**彻底重启了魔兽客户端**。
- **Q：游戏中人声感觉偏小？**
  - 右键小地图图标将「音频声道」切为 **`Master`**（或输入 `/azn channel Master`），即可绕过较低的「对话」音量滑块。
- **Q：发现某条旁白读音、细节或时间线有瑕疵怎么办？**
  - 直接点击说书卡底部的「标错」按钮（或输入 `/azn flag 具体说明`），并在 [GitHub Issues](https://github.com/hengheng2100/AzerothNarrator/issues) 提交给我们，每一条反馈都会帮助我们把艾泽拉斯故事集打磨得更好！

---

## ⚖️ 开源协议与合规声明

- **插件源码**（`AzerothNarrator/*.lua`）：采用 **MIT License** 开源。
- **原创剧情文本、手绘贴图与语音资产**（`AzerothNarrator_Lore/`、`Textures/`、各分卷语音包）：采用 **CC BY-NC-SA 4.0**（署名-非商业使用-相同方式共享），禁止任何形式的商业倒卖或去署名搬运。
- **版权声明**：本项目所有旁白均为原创导览解说，不包含任何暴雪原版任务文本或第三方 GPL 任务库。*World of Warcraft / 魔兽世界* 及相关名称为暴雪娱乐（Blizzard Entertainment）注册商标，本项目为非官方粉丝开源作品。详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
