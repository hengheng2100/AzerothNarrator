-- AzerothNarrator Init: Namespace, defaults, and UTF-8/faction utilities
local ADDON_NAME = ...
local AN = {}
_G.AzerothNarrator = AN

AN.ADDON_NAME = ADDON_NAME
AN.VERSION = "1.0.2"

function AN.GetDefaultLocale()
    local loc = (GetLocale and GetLocale()) or "zhCN"
    if loc == "zhCN" or loc == "zhTW" then
        return "zhCN"
    end
    return "enUS"
end

function AN.GetEffectiveLocale()
    local pref = AN.db and AN.db.preferredLocale
    if not pref or pref == "" or pref == "auto" then
        return AN.GetDefaultLocale()
    end
    return pref
end

AN.DEFAULTS = {
    enabled = true,
    mode = "auto",                  -- auto | tts | audio
    soundChannel = "Dialog",        -- Dialog | Master | SFX (Master bypasses lower Dialog slider)
    preferredVoicePack = "auto",    -- "auto" or specific packId e.g. "zhCN_qwen_storyteller_tavern"
    preferredLocale = "auto",       -- "auto" (follow client GetLocale) | "zhCN" | "enUS"
    preferredStyle = "tavern",
    voiceID = nil,                  -- native TTS fallback voiceID
    rate = nil,                     -- native TTS fallback rate (-10..10)
    volume = nil,                   -- native TTS fallback volume (0..100)
    subtitles = true,
    onlyOnce = true,                -- each node plays automatically at most once per character
    enableZone = true,
    enableQuest = true,
    enableArc = true,
    enableWorld = true,
    muteInFlight = true,            -- suppress zone/subzone narration while on flight path or flying
    pauseInDialog = true,           -- hold new automatic narrations while talking to NPC / reading quests
    keepBgSound = true,             -- temporarily keep Sound_EnableSoundWhenGameIsInBG=1 during narration so Alt-Tab never cuts voice
    combatMode = "defer",           -- defer (finish current, delay queue until OOC) | pause (stop immediately) | ignore
    acceptDelay = 1.5,
    zoneDebounce = 1.5,
    postDialogDelay = 1.2,          -- settle delay (sec) after closing NPC gossip/quest window before resuming queue
    loadingSettleDelay = 4.0,       -- settle delay (sec) after dungeon/hearth/portal loading screen before triggering
    combatResumeDelay = 2.2,        -- settle delay (sec) after leaving combat before resuming deferred queue
    maxAutoQueue = 2,               -- max waiting automatic items in queue (prevents hub quest-burst backlog)
    postPrologueGap = 15,           -- breathing gap (sec) after welcome prologue finishes before next auto narration
    startingZoneDelay = 30,         -- extra delay (sec) before zone/subzone narration in racial starting areas
    cinematicGrace = 4.0,           -- delay (sec) after Blizzard intro cinematic ends before first narration
    uiAutoHideDelay = 0.8,          -- delay (sec) before fading out subtitle bar after playback ends
    debug = false,
    priorities = {
        manual = 100,
        first_rest = 90,
        book_read = 85,
        chat_keyword = 85,
        easter_egg = 85,
        dungeon_intro = 80,
        arc_chapter = 70,
        arc_recap = 70,
        quest_complete = 62,
        quest_accept = 60,
        zone_enter = 45,
        subzone_enter = 40,
        world_lore = 20,
    },
    frame = { point = "BOTTOMLEFT", x = 28, y = 360 },
    minimap = { hide = false, angle = 150, icon = "chronicle" },
    camera = {
        enabled = false,            -- dormant by default (experimental; does nothing unless explicitly enabled)
        scope = "opening",          -- "opening" (only prologue/first_rest)
        fadeUI = true,              -- gently fade non-essential UI while stationary OOC
        letterbox = true,           -- 2.35:1 black bars + warm hearth vignette
        orbit = true,               -- slow gentle orbit while stationary
        audioDuck = true,           -- smoothly duck background music & ambience during narration
        respectDynamicCam = true,   -- avoid fighting DynamicCam CVars if installed
    },
    flags = {},
}

function AN.Print(fmt, ...)
    local msg = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)
    local prefix = (AN.L and AN.L.CHAT_PREFIX) or "|cffe6b34d[AzerothNarrator]|r "
    DEFAULT_CHAT_FRAME:AddMessage(prefix .. msg)
end

function AN.Debug(fmt, ...)
    if AN.db and AN.db.debug then
        AN.Print("|cff888888" .. fmt .. "|r", ...)
    end
end

function AN.CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            AN.CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

function AN.GetPlayerFaction()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    if f == "Alliance" then return "alliance" end
    if f == "Horde" then return "horde" end
    return "common"
end

function AN.IsInFlight()
    if UnitOnTaxi and UnitOnTaxi("player") then return true end
    if IsFlying and IsFlying() then return true end
    return false
end

-- All 6 racial starting valleys/plateaus (enclosed Lv 1-5 starter areas).
-- While inside these subzones, suppress the parent zone_enter narration so new characters
-- hear ONLY their starting valley story first, and hear the grand parent zone intro
-- right when they step out of the valley into the wider world!
AN.STARTING_VALLEY_SUBZONES = {
    -- 人类 · 北郡 / Human - Northshire
    ["北郡修道院"] = true,
    ["北郡山谷"] = true,
    ["北郡农场"] = true,
    ["北郡河"] = true,
    ["回音山矿洞"] = true,
    ["Northshire Abbey"] = true,
    ["Northshire Valley"] = true,
    ["Northshire Vineyards"] = true,
    ["Northshire River"] = true,
    ["Echo Ridge Mine"] = true,
    -- 矮人/侏儒 · 寒脊山谷 / Dwarf & Gnome - Coldridge Valley
    ["安威玛尔"] = true,
    ["寒脊山谷"] = true,
    ["寒脊山小径"] = true,
    ["Anvilmar"] = true,
    ["Coldridge Valley"] = true,
    ["Coldridge Pass"] = true,
    -- 亡灵 · 丧钟镇 / Undead - Deathknell
    ["灰影墓穴"] = true,
    ["丧钟镇"] = true,
    ["夜行蜘蛛洞穴"] = true,
    ["Shadow Grave"] = true,
    ["Deathknell"] = true,
    ["Night Web's Hollow"] = true,
    -- 兽人/巨魔 · 试炼谷 / Orc & Troll - Valley of Trials
    ["大兽穴"] = true,
    ["试炼谷"] = true,
    ["火刃集会所"] = true,
    ["The Den"] = true,
    ["Valley of Trials"] = true,
    ["Burning Blade Coven"] = true,
    -- 牛头人 · 纳拉其营地 / 红云台地 / Tauren - Camp Narache & Red Cloud Mesa
    ["纳拉其营地"] = true,
    ["红云台地"] = true,
    ["刺刃峡谷"] = true,
    ["Camp Narache"] = true,
    ["Red Cloud Mesa"] = true,
    ["Brambleblade Ravine"] = true,
    -- 暗夜精灵 · 幽影谷 / Night Elf - Shadowglen
    ["幽影谷"] = true,
    ["奥达希尔"] = true,
    ["黑丝洞"] = true,
    ["Shadowglen"] = true,
    ["Aldrassil"] = true,
    ["Shadowthread Cave"] = true,
}

-- Map spawn buildings/valleys to their primary starting-area subzone trigger key
AN.STARTING_SUBZONE_ALIAS = {
    ["北郡山谷"] = "北郡修道院",
    ["安威玛尔"] = "寒脊山谷",
    ["灰影墓穴"] = "丧钟镇",
    ["大兽穴"] = "试炼谷",
    ["红云台地"] = "纳拉其营地",
    ["奥达希尔"] = "幽影谷",
    ["Northshire Valley"] = "Northshire Abbey",
    ["Anvilmar"] = "Coldridge Valley",
    ["Shadow Grave"] = "Deathknell",
    ["The Den"] = "Valley of Trials",
    ["Red Cloud Mesa"] = "Camp Narache",
    ["Aldrassil"] = "Shadowglen",
}

function AN.IsQuestDone(questID)
    if not questID then return true end
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        return C_QuestLog.IsQuestFlaggedCompleted(questID)
    end
    if IsQuestFlaggedCompleted then
        return IsQuestFlaggedCompleted(questID)
    end
    return true
end

function AN.CharCount(text)
    local n = 0
    for _ in string.gmatch(text or "", "[%z\1-\127\194-\244][\128-\191]*") do
        n = n + 1
    end
    return n
end

local DELIMS = { "……", "。", "！", "？", "；" }
local CLOSERS = { "”", "」", "』", "）", "\"", "'", ")" }
local EN_ABBREVS = {
    ["Mr."] = true, ["Mrs."] = true, ["Ms."] = true, ["Dr."] = true,
    ["St."] = true, ["Capt."] = true, ["Sgt."] = true, ["Lt."] = true,
    ["Gen."] = true, ["Prof."] = true, ["Jr."] = true, ["Sr."] = true,
}

local function IsMostlyAscii(text)
    local total, ascii = 0, 0
    for b in string.gmatch(text or "", ".") do
        total = total + 1
        if string.byte(b) < 128 then ascii = ascii + 1 end
    end
    return total > 0 and (ascii / total) > 0.7
end

function AN.SplitSentences(text)
    text = text or ""
    local isEn = IsMostlyAscii(text)
    local raw, buf = {}, {}
    local i, n = 1, #text
    while i <= n do
        local hit
        for _, d in ipairs(DELIMS) do
            if text:sub(i, i + #d - 1) == d then
                hit = d
                break
            end
        end
        if not hit and isEn then
            local ch = text:sub(i, i)
            if ch == "!" or ch == "?" or ch == "." then
                -- Avoid splitting inside "..." or abbreviations like "St."
                local prevDot = (ch == "." and i > 1 and text:sub(i - 1, i - 1) == ".")
                local nextDot = (ch == "." and i < n and text:sub(i + 1, i + 1) == ".")
                local nxt = (i < n) and text:sub(i + 1, i + 1) or ""
                local atBoundary = (nxt == "" or nxt:match("[%s\"'%)%]”]"))
                if not prevDot and not nextDot and atBoundary then
                    local curWord = (table.concat(buf) .. ch):match("([%a]+%.)$")
                    if not (curWord and EN_ABBREVS[curWord]) then
                        hit = ch
                    end
                end
            end
        end
        if hit then
            buf[#buf + 1] = hit
            i = i + #hit
            local again = true
            while again do
                again = false
                for _, c in ipairs(CLOSERS) do
                    if text:sub(i, i + #c - 1) == c then
                        buf[#buf + 1] = c
                        i = i + #c
                        again = true
                    end
                end
            end
            local seg = table.concat(buf):gsub("^%s+", "")
            if seg ~= "" then raw[#raw + 1] = seg end
            buf = {}
        else
            buf[#buf + 1] = text:sub(i, i)
            i = i + 1
        end
    end
    local tail = table.concat(buf):gsub("^%s+", "")
    if tail:match("%S") then raw[#raw + 1] = tail end

    local minLast = isEn and 42 or 12
    local minCur = isEn and 28 or 8
    local maxLen = isEn and 160 or 60
    local joiner = isEn and " " or ""

    local out = {}
    for _, s in ipairs(raw) do
        local last = out[#out]
        if last and (AN.CharCount(last) < minLast or AN.CharCount(s) < minCur)
            and AN.CharCount(last) + AN.CharCount(s) <= maxLen then
            out[#out] = last .. joiner .. s
        else
            out[#out + 1] = s
        end
    end
    return out
end
