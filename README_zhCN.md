# 艾泽拉斯说书人 (AzerothNarrator) — 48张地图全配音炉火说书人

<p align="center">
  <strong>专为《魔兽世界：无限》1.60.1打造的防剧透、双阵营视角全配音炉火说书人 + 个人冒险书（48地图 / 2360条中英配音）</strong>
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
  <img alt="Zones Covered" src="https://img.shields.io/badge/覆盖范围-48%20张地图%20%7C%201%2C009%20个故事节点-3b6e8c?style=flat-square" />
  <img alt="Pure Lua" src="https://img.shields.io/badge/100%25%20纯%20Lua-零外部程序-2e7d32?style=flat-square" />
</p>

---

> *“坐下来暖暖身子吧，冒险者。这一路上，我会陪你穿过艾泽拉斯的荒野与战场，替你讲讲那些羊皮卷背后、没来得及写完的恩怨……”*

## ✨ 为什么你会爱上「艾泽拉斯说书人」？

- **不是机械读任务，而是有血有肉的炉火说书**：覆盖**东部王国 26 图 + 卡利姆多 22 图**（含无限服 1.60.1 原创区域与任务线），总计 **1,009 个故事节点、2,360 条中英双语原创配音**（中文男声炉火说书 10.9 小时 + 英文女声酒馆叙事 12.2 小时，游戏内一键实时切换）。
- **酒馆暗金说书卡 + 手绘烛光古卷小地图图标**：右键小地图图标一站开关所有功能。
- **未来考虑附赠有缘人「个人有声冒险书」**（默认关闭，按需开启）支持一键导出回忆录。

---

## 📦 下载与安装

| 下载包 | 体积（约） | 说明 |
|---|---:|---|
| **① 主插件包（必装）** `AzerothNarrator-v1.0.2.zip` | **~0.9 MB** | 核心引擎 + 中英双语字幕故事包 |
| **② 中文语音包（推荐）** `AzerothNarrator-Voice-zhCN-v1.0.2.zip` | **~151 MB** | 中文男声炉火说书全套音频（10.9 小时） |
| **③ 英文语音包（可选）** `AzerothNarrator-Voice-enUS-v1.0.2.zip` | **~153 MB** | 英文女声酒馆叙事全套音频（12.2 小时） |
| **★ 中文懒人整合包（一步到位）** `AzerothNarrator-CN-AllInOne-v1.0.2.zip` | **~152 MB** | 内含主包 + 字幕 + 全套中文语音，解压即听 |

### 安装步骤
1. 前往 [GitHub Releases](https://github.com/hengheng2100/AzerothNarrator/releases) 下载 **① 主插件包** 与所需语言的 **语音包**，将包内文件夹解压至 `<魔兽目录>\_forever_\Interface\AddOns\`。
2. **⚠️ 首次安装或新增语音包后，请彻底重启魔兽客户端**（不要只 `/reload`，魔兽仅在冷启动时扫描新增音频与贴图）。
3. 在角色选择界面勾选插件与语音分卷即可畅听；若人声偏小，右键小地图图标将「音频声道」切换为 **Master** 即可。

---

## 🎮 快捷操作与反馈

- **小地图「烛光古卷」图标**：右键一站开关全部功能（语言/语音包切换、声道、字幕、冒险书等），也可在聊天栏输入 `/azn` 查看命令列表。
- **剧情勘误与建议**：点击说书卡「标错」按钮或在 [GitHub Issues](https://github.com/hengheng2100/AzerothNarrator/issues) 提交反馈。

---

## ⚖️ 开源协议与声明

- 插件源码（`AzerothNarrator/*.lua`）采用 **MIT License**；原创剧情文本、手绘贴图与语音资产采用 **CC BY-NC-SA 4.0**。
- 100% 纯 Lua 插件，零外部程序，不含任何暴雪原版任务文本。详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
