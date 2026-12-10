-- AzerothNarrator Journey: Opt-in low-overhead personal adventure chronicler & JSON exporter
-- Performance rule: ZERO events registered until the player explicitly authorizes & enables recording.
local AN = _G.AzerothNarrator
if not AN then return end

local Journey = {
    activeDungeon = nil,
    confirmClearUntil = 0,
}
AN.Journey = Journey

local jf = CreateFrame("Frame")
Journey.eventFrame = jf

-- Consolidated runtime state, compiled patterns & constants (keeps Lua 5.1 closure upvalues < 20, well below the 60 limit)
local RT = {
    playerClassEn = nil,
    lastHostileTarget = nil,
    lastHostileIsPlayer = false,
    lastHostileAt = 0,
    trackedRareName = nil,
    trackedRareClass = nil,
    trackedRareAt = 0,
    lastCloseCallAt = 0,
    lastStandingAt = 0,
    lastMoney = nil,
    lastBrokeAt = 0,
    lastRescuedAt = 0,
    lastDrunkAt = 0,
    lastSpiritHealerAt = 0,
    lastRespecAt = 0,
    lastTradeAt = 0,
    lastRollAt = 0,
    lastFishingAt = 0,
    lastGearBrokenAt = 0,
    lastSummonAt = 0,
    lastFatigueAt = 0,
    lastScreenshotAt = 0,
    lastReadyCheckAt = 0,
    lastGiantSlayerAt = 0,
    lastDiedAt = 0,
    releasedSpiritSinceDeath = false,
    sessionStartAt = 0,
    sessionDateStr = nil,
    lastBuffSeenAt = {},
    onTaxiTrack = false,
    taxiFromZone = nil,
    currentZoneName = nil,
    currentZoneEnteredAt = 0,
    currentWasResting = false,
    inActiveBgName = nil,
    bgOutcomeLogged = false,
    skillCheckPending = false,
    guildCheckPending = false,
    spellCheckPending = false,
    bagCheckPending = false,
    talentCheckPending = false,
    auraCheckPending = false,
    tradeBothAccepted = false,
    tradePartner = nil,
}

local PAT = {
    selfLootPrefixes = nil,
    selfCraftPrefixes = nil,
    duelPatterns = nil,
    repPattern = nil,
    REVERED_LABEL = nil,
    EXALTED_LABEL = nil,
    HATED_LABEL = nil,
    DISCOVER_PREFIX = nil,
    AUCTION_SOLD_PAT = nil,
    AUCTION_WON_PAT = nil,
    LEARN_RECIPE_PAT = nil,
    NEW_TAXI_MSG = nil,
    DRUNK_PATTERNS = nil,
    ROLL_SYSTEM_PAT = nil,
    LOOT_ROLL_PATTERNS = nil,
}

-- WoW 12.0 / 1.60.1 Secret Value guard: never compare/format/store secret values
local function IsSafeVal(v)
    if v == nil then return false end
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, v)
        if not ok or secret then return false end
    end
    return true
end

local function SafeStr(v)
    if IsSafeVal(v) and type(v) == "string" and v ~= "" then return v end
    return nil
end

local function SafeNum(v)
    if IsSafeVal(v) and type(v) == "number" then return v end
    return nil
end

local function GetSpellNameSafe(sid)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, sid)
        if ok and type(info) == "table" and SafeStr(info.name) then return info.name end
    end
    if GetSpellInfo then
        local ok, name = pcall(GetSpellInfo, sid)
        if ok and SafeStr(name) then return name end
    end
    return "Spell #" .. tostring(sid)
end

local CFG = {
    MAX_EVENTS = 2500,
    DEATH_MERGE_WINDOW = 900,
    CLOSE_CALL_COOLDOWN = 1800,
    BROKE_COOLDOWN = 86400,
    DRUNK_COOLDOWN = 86400,
    SPIRIT_HEALER_COOLDOWN = 300,
    FISHING_COOLDOWN = 21600,
    WORLD_BUFF_COOLDOWN = 7200,
    GOLD_TIERS = { 1, 10, 50, 100, 500, 1000 },
    PROF_TIERS = { 1, 150, 225, 300 },
    BAG_TIERS = { 14, 16, 18 },
    HK_TIERS = { 1, 10, 50, 100, 500, 1000 },
    SET_TIERS = { 2, 4, 6, 8 },
    DEATHLESS_TIERS = { 10, 20, 30, 40, 50 },
    ANNIVERSARY_TIERS = { 30, 100, 365 },
    RECIPE_TIERS = { 50, 100, 200 },
    PROF_HEADERS = {
        ["专业"] = true, ["辅助技能"] = true,
        ["Professions"] = true, ["Secondary Skills"] = true,
        ["Trade Skills"] = true,
    },
    WEAPON_HEADERS = {
        ["武器技能"] = true, ["Weapon Skills"] = true,
    },
    CORE_GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 15, 16 },
    SET_SCAN_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17 },
    DURABILITY_SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17 },
}
-- Iconic Classic micro-landmarks (O(1) lookup on subzone change; bilingual zhCN + enUS)
local ICONIC_LANDMARKS = {
    ["狮王之傲旅店"] = "lions_pride_inn", ["Lion's Pride Inn"] = "lions_pride_inn",
    ["黑暗之门"] = "dark_portal", ["The Dark Portal"] = "dark_portal",
    ["古拉巴什竞技场"] = "gurubashi_arena", ["Gurubashi Arena"] = "gurubashi_arena",
    ["藏宝海湾"] = "booty_bay", ["Booty Bay"] = "booty_bay",
    ["南海镇"] = "southshore", ["Southshore"] = "southshore",
    ["塔伦米尔"] = "tarren_mill", ["Tarren Mill"] = "tarren_mill",
    ["屠魔峡谷"] = "demon_fall_canyon", ["Demon Fall Canyon"] = "demon_fall_canyon",
    ["圣光之愿礼拜堂"] = "lights_hope", ["Light's Hope Chapel"] = "lights_hope",
    ["甲虫之台"] = "scarab_dais", ["The Scarab Dais"] = "scarab_dais",
    ["安其拉之门"] = "gates_of_aq", ["Gates of Ahn'Qiraj"] = "gates_of_aq",
    ["永望镇"] = "everlook", ["Everlook"] = "everlook",
    ["加基森"] = "gadgetzan", ["Gadgetzan"] = "gadgetzan",
    ["十字路口"] = "crossroads", ["The Crossroads"] = "crossroads",
    ["棘齿城"] = "ratchet", ["Ratchet"] = "ratchet",
    ["大锻炉"] = "great_forge", ["The Great Forge"] = "great_forge",
    ["教堂广场"] = "cathedral_square", ["Cathedral Square"] = "cathedral_square",
    ["洛丹伦废墟"] = "ruins_of_lordaeron", ["Ruins of Lordaeron"] = "ruins_of_lordaeron",
    ["矿道地铁"] = "deeprun_tram", ["Deeprun Tram"] = "deeprun_tram",
    ["拉文霍德庄园"] = "ravenholdt", ["Ravenholdt Manor"] = "ravenholdt",
    ["壁炉谷"] = "hearthglen", ["Hearthglen"] = "hearthglen",
}
local CLASSIC_KEY_ITEMS = {
    { id = 7146,  zh = "血色十字军钥匙", en = "The Scarlet Key" },
    { id = 6893,  zh = "车间钥匙",       en = "Workshop Key" },
    { id = 9240,  zh = "祖尔法拉克之槌", en = "Mallet of Zul'Farrak" },
    { id = 11000, zh = "暗炉钥匙",       en = "Shadowforge Key" },
    { id = 17191, zh = "塞雷布拉斯节杖", en = "Scepter of Celebras" },
    { id = 13704, zh = "骸骨钥匙",       en = "Skeleton Key" },
    { id = 12382, zh = "城市大门钥匙",   en = "Key to the City" },
    { id = 18249, zh = "月牙钥匙",       en = "Crescent Key" },
    { id = 12344, zh = "晋升印章",       en = "Seal of Ascension" },
    { id = 16309, zh = "龙火护符",       en = "Drakefire Amulet" },
}
local WORLD_BUFF_SPELLS = {
    { sid = 22888, key = "dragonslayer" }, -- Rallying Cry of the Dragonslayer
    { sid = 24425, key = "zandalar" },     -- Spirit of Zandalar
    { sid = 16609, key = "warchief" },     -- Warchief's Blessing
    { sid = 15366, key = "songflower" },   -- Songflower Serenade
    { sid = 23768, key = "dmf" }, { sid = 23766, key = "dmf" },
    { sid = 23736, key = "dmf" }, { sid = 23738, key = "dmf" },
    { sid = 23737, key = "dmf" }, { sid = 23735, key = "dmf" },
    { sid = 23767, key = "dmf" }, { sid = 23769, key = "dmf" },
}
local FUN_BUFF_SPELLS = {
    { sid = 8219,  key = "deviate" }, { sid = 8220,  key = "deviate" },
    { sid = 16591, key = "noggenfogger" }, { sid = 16593, key = "noggenfogger" }, { sid = 16595, key = "noggenfogger" },
}
-- Iconic Classic class soul spells/forms & armor/training rites (locale-independent spell IDs)
local CLASS_SOUL_SPELLS = {
    WARRIOR = { 71, 674, 750, 2458, 1680, 12294, 23881, 23922 },
    PALADIN = { 750, 7328, 13819, 23214, 642, 20473 },
    HUNTER  = { 674, 8737, 1515, 5384, 19434, 19574 },
    ROGUE   = { 674, 1784, 1804, 2842, 1856, 13750, 14177 },
    PRIEST  = { 2006, 1706, 15473, 10060, 15286 },
    SHAMAN  = { 8737, 2008, 2645, 556, 20608, 17364, 16166 },
    MAGE    = { 118, 130, 1953, 3561, 3562, 3565, 3567, 3563, 3566, 10059, 11416, 11419, 11417, 11418, 11420, 11958, 11129 },
    WARLOCK = { 688, 697, 698, 712, 691, 5697, 5784, 23161, 1122 },
    DRUID   = { 5487, 1066, 768, 783, 20484, 24858 },
}
-- Classic profession specialization branches (locale-independent spell IDs)
local PROF_SPEC_SPELLS = {
    20219, 20222,               -- Gnomish / Goblin Engineering
    9787, 9788,                 -- Weaponsmith / Armorsmith
    17039, 17040, 17041,        -- Master Swordsmith / Hammersmith / Axesmith
    10656, 10658, 10660,        -- Dragonscale / Elemental / Tribal Leatherworking
}
local CUSTOM_ICON_PATH = "Interface\\AddOns\\AzerothNarrator\\Textures\\HearthChronicle"

-- Seasonal Azeroth festivals (pure local calendar check once per login: zero API risk, zero lag)
local HOLIDAY_WINDOWS = {
    { id = "winter_veil",  zh = "冬幕节",     en = "Feast of Winter Veil",   m1 = 12, d1 = 16, m2 = 12, d2 = 31 },
    { id = "winter_veil",  zh = "冬幕节",     en = "Feast of Winter Veil",   m1 = 1,  d1 = 1,  m2 = 1,  d2 = 2  },
    { id = "lunar",        zh = "春节庆典",   en = "Lunar Festival",         m1 = 1,  d1 = 22, m2 = 2,  d2 = 12 },
    { id = "love",         zh = "情人节",     en = "Love is in the Air",     m1 = 2,  d1 = 10, m2 = 2,  d2 = 20 },
    { id = "noblegarden",  zh = "复活节",     en = "Noblegarden",            m1 = 4,  d1 = 1,  m2 = 4,  d2 = 22 },
    { id = "childrens",    zh = "儿童周",     en = "Children's Week",        m1 = 4,  d1 = 28, m2 = 5,  d2 = 7  },
    { id = "midsummer",    zh = "仲夏火焰节", en = "Midsummer Fire Festival",m1 = 6,  d1 = 21, m2 = 7,  d2 = 5  },
    { id = "brewfest",     zh = "美酒节",     en = "Brewfest",               m1 = 9,  d1 = 20, m2 = 10, d2 = 6  },
    { id = "hallows_end",  zh = "万圣节",     en = "Hallow's End",           m1 = 10, d1 = 18, m2 = 11, d2 = 1  },
    { id = "pilgrims",     zh = "感恩节",     en = "Pilgrim's Bounty",       m1 = 11, d1 = 20, m2 = 11, d2 = 28 },
}

local function GetActiveHoliday()
    local m = tonumber(date("%m")) or 0
    local d = tonumber(date("%d")) or 0
    local y = date("%Y") or "2026"
    local md = m * 100 + d
    for i = 1, #HOLIDAY_WINDOWS do
        local h = HOLIDAY_WINDOWS[i]
        if md >= (h.m1 * 100 + h.d1) and md <= (h.m2 * 100 + h.d2) then
            return h.id, h.zh, h.en, y
        end
    end
    return nil
end

local function GetSlotItemNameSafe(slot)
    if not GetInventoryItemLink then return nil end
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    link = ok and SafeStr(link) or nil
    if not link then return nil end
    return link:match("|h%[(.-)%]|h")
end

local function GetTalentSummarySafe()
    if not (GetNumTalentTabs and GetTalentTabInfo) then return nil, nil end
    local okN, num = pcall(GetNumTalentTabs)
    num = okN and SafeNum(num) or 0
    if num <= 0 then return nil, nil end
    local parts, total = {}, 0
    for i = 1, math.min(num, 3) do
        local ok, a, b, c, d, e = pcall(GetTalentTabInfo, i)
        if ok then
            local tName = SafeStr(type(a) == "string" and a or b)
            local pts = SafeNum(type(a) == "string" and c or e) or SafeNum(c) or 0
            if tName then
                parts[#parts + 1] = string.format("%s:%d", tName, pts)
                total = total + pts
            end
        end
    end
    if #parts == 0 then return nil, nil end
    if total == 0 then return nil, 0 end
    return table.concat(parts, " / "), total
end

local function HasResurrectionSicknessSafe()
    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, 15007)
        if ok and type(aura) == "table" then return true end
    end
    if UnitDebuff then
        for i = 1, 40 do
            local ok, name, _, _, _, _, _, _, _, _, spellId = pcall(UnitDebuff, "player", i)
            if not ok or not IsSafeVal(name) or not name then break end
            if SafeNum(spellId) == 15007 then return true end
        end
    end
    return false
end

local function GetCurrentContinentSafe()
    if IsInInstance and IsInInstance() then return nil, nil end
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then return nil, nil end
    local okM, mapId = pcall(C_Map.GetBestMapForUnit, "player")
    mapId = okM and SafeNum(mapId) or nil
    if not mapId or mapId <= 0 then return nil, nil end
    local cur = mapId
    for _ = 1, 6 do
        local okI, info = pcall(C_Map.GetMapInfo, cur)
        if not okI or type(info) ~= "table" then break end
        local mid = SafeNum(info.mapID)
        local mtype = SafeNum(info.mapType)
        if mid == 1415 or mid == 1414 or mtype == 2 then
            local fallback = (mid == 1415 and "Eastern Kingdoms") or (mid == 1414 and "Kalimdor") or ("Continent #" .. tostring(mid))
            return mid, SafeStr(info.name) or fallback
        end
        local parent = SafeNum(info.parentMapID)
        if not parent or parent <= 0 or parent == cur then break end
        cur = parent
    end
    return nil, nil
end

------------------------------------------------------------------------
-- Utility Helpers
------------------------------------------------------------------------
local function GetZoneInfo()
    local z = (GetRealZoneText and GetRealZoneText()) or ""
    local sub = (GetSubZoneText and GetSubZoneText()) or ""
    local mapId = (C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")) or 0
    return z, sub, mapId
end

local function SnapshotPartyNames(maxCount)
    local limit = maxCount or 5
    local names = {}
    local inRaid = IsInRaid and IsInRaid()
    local num = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if num <= 1 then return nil end

    local prefix = inRaid and "raid" or "party"
    local upper = inRaid and math.min(num, 40) or math.min(num - 1, 4)
    local myName = UnitName and UnitName("player")
    for i = 1, upper do
        local unit = prefix .. i
        if UnitExists and UnitExists(unit) and not UnitIsUnit(unit, "player") then
            local n = UnitName(unit)
            if n and n ~= "" and n ~= myName and n ~= UNKNOWNOBJECT then
                names[#names + 1] = n
                if #names >= limit then break end
            end
        end
    end
    return #names > 0 and names or nil
end

local function InitSelfLootPrefixes()
    if PAT.selfLootPrefixes then return end
    PAT.selfLootPrefixes = {}
    local globals = {
        LOOT_ITEM_SELF,
        LOOT_ITEM_SELF_MULTIPLE,
        LOOT_ITEM_PUSHED_SELF,
        LOOT_ITEM_PUSHED_SELF_MULTIPLE,
        LOOT_ITEM_CREATED_SELF,
        LOOT_ITEM_CREATED_SELF_MULTIPLE,
        LOOT_ITEM_BONUS_ROLL_SELF,
    }
    local seen = {}
    for _, tpl in ipairs(globals) do
        if type(tpl) == "string" then
            local idx = tpl:find("%s", 1, true)
            if idx and idx > 1 then
                local pre = tpl:sub(1, idx - 1)
                if not seen[pre] then
                    seen[pre] = true
                    PAT.selfLootPrefixes[#PAT.selfLootPrefixes + 1] = pre
                end
            end
        end
    end
end

local function IsSelfLootMessage(msg)
    if not PAT.selfLootPrefixes then InitSelfLootPrefixes() end
    for i = 1, #PAT.selfLootPrefixes do
        local pre = PAT.selfLootPrefixes[i]
        if msg:sub(1, #pre) == pre then
            return true
        end
    end
    return false
end

local function InitSelfCraftPrefixes()
    if PAT.selfCraftPrefixes then return end
    PAT.selfCraftPrefixes = {}
    local seen = {}
    for _, tpl in ipairs({ LOOT_ITEM_CREATED_SELF, LOOT_ITEM_CREATED_SELF_MULTIPLE }) do
        if type(tpl) == "string" then
            local idx = tpl:find("%s", 1, true)
            if idx and idx > 1 then
                local pre = tpl:sub(1, idx - 1)
                if not seen[pre] then
                    seen[pre] = true
                    PAT.selfCraftPrefixes[#PAT.selfCraftPrefixes + 1] = pre
                end
            end
        end
    end
end

local function IsSelfCraftMessage(msg)
    if not PAT.selfCraftPrefixes then InitSelfCraftPrefixes() end
    for i = 1, #PAT.selfCraftPrefixes do
        local pre = PAT.selfCraftPrefixes[i]
        if msg:sub(1, #pre) == pre then
            return true
        end
    end
    return false
end

local function GlobalFmtToPattern(tpl)
    if type(tpl) ~= "string" or tpl == "" then return nil end
    -- Escape Lua pattern specials, then turn %s / %1$s / %2$s into (.+) and %d / %1$d into (%d+)
    local p = tpl:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%%d+%%%$s", "(.+)"):gsub("%%%%s", "(.+)")
    p = p:gsub("%%%%%d+%%%$d", "(%%d+)"):gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end

local function BuildLootRollPattern(tpl, srcKind)
    if type(tpl) ~= "string" or tpl == "" then return nil end
    -- Standard Blizzard LOOT_ROLL_ROLLED_NEED/GREED args are: (1=rollNum, 2=itemLink, 3=playerName)
    local order = {}
    local seq = 0
    for pos, kind in tpl:gmatch("%%(%d*)%$?([sd])") do
        seq = seq + 1
        local argIdx = (pos ~= "" and tonumber(pos)) or seq
        order[#order + 1] = argIdx
    end
    local valIdx, itemIdx, whoIdx
    for i = 1, #order do
        if order[i] == 1 then valIdx = i
        elseif order[i] == 2 then itemIdx = i
        elseif order[i] == 3 then whoIdx = i end
    end
    local pat = GlobalFmtToPattern(tpl)
    if pat and valIdx and whoIdx then
        return { pat = pat, src = srcKind, valIdx = valIdx, itemIdx = itemIdx, whoIdx = whoIdx }
    end
    return nil
end

local function InitSystemPatterns()
    if PAT.duelPatterns then return end
    PAT.duelPatterns = {}
    if type(DUEL_WINNER_KNOCKOUT) == "string" then
        local p = GlobalFmtToPattern(DUEL_WINNER_KNOCKOUT)
        if p then PAT.duelPatterns[#PAT.duelPatterns + 1] = { pat = p, kind = "knockout" } end
    end
    if type(DUEL_WINNER_RETREAT) == "string" then
        local p = GlobalFmtToPattern(DUEL_WINNER_RETREAT)
        if p then PAT.duelPatterns[#PAT.duelPatterns + 1] = { pat = p, kind = "retreat" } end
    end
    PAT.REVERED_LABEL = (type(FACTION_STANDING_LABEL7) == "string" and FACTION_STANDING_LABEL7 ~= "") and FACTION_STANDING_LABEL7 or nil
    PAT.EXALTED_LABEL = (type(FACTION_STANDING_LABEL8) == "string" and FACTION_STANDING_LABEL8 ~= "") and FACTION_STANDING_LABEL8 or nil
    PAT.HATED_LABEL = (type(FACTION_STANDING_LABEL1) == "string" and FACTION_STANDING_LABEL1 ~= "") and FACTION_STANDING_LABEL1 or nil
    if type(FACTION_STANDING_CHANGED) == "string" then
        -- Detect arg order: zhCN is "你在%2$s中的声望达到了%1$s。" (or %s), enUS is "You are now %s with %s."
        local swapped = FACTION_STANDING_CHANGED:find("%2$s", 1, true)
            and FACTION_STANDING_CHANGED:find("%1$s", 1, true)
            and (FACTION_STANDING_CHANGED:find("%2$s", 1, true) < FACTION_STANDING_CHANGED:find("%1$s", 1, true))
        PAT.repPattern = { pat = GlobalFmtToPattern(FACTION_STANDING_CHANGED), factionFirst = swapped and true or false }
    end
    if type(ERR_ZONE_EXPLORED) == "string" then
        local idx = ERR_ZONE_EXPLORED:find("%s", 1, true)
        if idx and idx > 1 then
            PAT.DISCOVER_PREFIX = ERR_ZONE_EXPLORED:sub(1, idx - 1)
        end
    end
    if type(ERR_AUCTION_SOLD_S) == "string" then
        PAT.AUCTION_SOLD_PAT = GlobalFmtToPattern(ERR_AUCTION_SOLD_S)
    end
    if type(ERR_AUCTION_WON_S) == "string" then
        PAT.AUCTION_WON_PAT = GlobalFmtToPattern(ERR_AUCTION_WON_S)
    end
    if type(ERR_LEARN_RECIPE_S) == "string" then
        PAT.LEARN_RECIPE_PAT = GlobalFmtToPattern(ERR_LEARN_RECIPE_S)
    end
    if type(ERR_NEWTAXIPATH) == "string" and ERR_NEWTAXIPATH ~= "" then
        PAT.NEW_TAXI_MSG = ERR_NEWTAXIPATH
    end
    if type(RANDOM_ROLL_RESULT) == "string" then
        PAT.ROLL_SYSTEM_PAT = GlobalFmtToPattern(RANDOM_ROLL_RESULT)
    end
    PAT.LOOT_ROLL_PATTERNS = {}
    for _, entry in ipairs({
        { tpl = LOOT_ROLL_ROLLED_NEED, src = "need" },
        { tpl = LOOT_ROLL_ROLLED_GREED, src = "greed" },
    }) do
        local rp = BuildLootRollPattern(entry.tpl, entry.src)
        if rp then PAT.LOOT_ROLL_PATTERNS[#PAT.LOOT_ROLL_PATTERNS + 1] = rp end
    end
    PAT.DRUNK_PATTERNS = {}
    for _, tpl in ipairs({ DRUNK_MESSAGE_ITEM_SELF4, DRUNK_MESSAGE_SELF4 }) do
        if type(tpl) == "string" and tpl ~= "" then
            local p = GlobalFmtToPattern(tpl)
            if p then PAT.DRUNK_PATTERNS[#PAT.DRUNK_PATTERNS + 1] = p end
        end
    end
end

local function GetTimeBucket()
    local h = tonumber(date("%H")) or 12
    if h >= 5 and h <= 10 then return "dawn"
    elseif h >= 11 and h <= 17 then return "day"
    elseif h >= 18 and h <= 22 then return "evening"
    else return "latenight" end
end

local function FormatDurationShort(sec, isEn)
    sec = math.floor(sec or 0)
    if sec >= 3600 then
        local h = math.floor(sec / 3600)
        local m = math.floor((sec % 3600) / 60)
        return isEn and string.format("%dh%dm", h, m) or string.format("%d小时%d分", h, m)
    elseif sec >= 60 then
        return isEn and string.format("%dm", math.floor(sec / 60)) or string.format("%d分钟", math.floor(sec / 60))
    else
        return isEn and string.format("%ds", sec) or string.format("%d秒", sec)
    end
end

local function TopNMap(map, limit)
    local arr = {}
    if type(map) == "table" then
        for k, v in pairs(map) do
            arr[#arr + 1] = { name = k, count = v }
        end
    end
    table.sort(arr, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)
    if limit and #arr > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = arr[i] end
        return trimmed
    end
    return arr
end

------------------------------------------------------------------------
-- Storage & Profile Lifecycle
------------------------------------------------------------------------
function Journey:GetData()
    if not AN.chardb then return nil end
    if type(AN.chardb.journey) ~= "table" then
        AN.chardb.journey = {
            schema = 1,
            authorized = false,
            enabled = false,
            authorizedAt = nil,
            preferredPov = "second_person",
            bookTagline = "",
            notifyMilestones = true,
            exportDigest = true,
            privacy = { anonymizeParty = false, hideRealm = false },
            profile = nil,
            seenZones = {},
            seenItems = {},
            seenSkills = nil,
            seenSpells = nil,
            seenReps = {},
            seenPets = {},
            seenHolidays = {},
            seenBooks = {},
            seenBGs = {},
            seenRevenges = {},
            seenKeys = nil,
            seenBuffs = {},
            seenLandmarks = {},
            seenSets = nil,
            seenCompPets = nil,
            seenReplays = {},
            seenTaxiZones = {},
            mainHand = nil,
            deathlessStartLv = nil,
            lastSeenAt = nil,
            lastMarathonAt = 0,
            lastLevelUpAt = nil,
            lastBindLoc = nil,
            lastGuild = nil,
            lastGuildRankIdx = nil,
            lastPvpRank = nil,
            lastContinent = nil,
            lastContinentName = nil,
            lastTalentPoints = nil,
            lastHkCount = nil,
            lastDkCount = nil,
            lastBankSlots = nil,
            summary = {
                deaths = 0,
                fallDeaths = 0,
                swimDeaths = 0,
                spiritHealer = 0,
                selfRevives = 0,
                gearBroken = 0,
                quests = 0,
                groupQuests = 0,
                dungeons = 0,
                battlegrounds = 0,
                bgWins = 0,
                bgLosses = 0,
                milestones = 0,
                memos = 0,
                chapters = 0,
                hearths = 0,
                closeCalls = 0,
                lastStandings = 0,
                revenges = 0,
                rescued = 0,
                duelWins = 0,
                duelLosses = 0,
                flights = 0,
                taxiNodes = 0,
                continentCrossings = 0,
                booksRead = 0,
                landmarks = 0,
                keysFound = 0,
                companionPets = 0,
                worldBuffs = 0,
                roll100 = 0,
                roll1 = 0,
                fishingTrips = 0,
                summons = 0,
                fatigueAlerts = 0,
                screenshots = 0,
                mailsSent = 0,
                readyChecks = 0,
                recipesLearned = 0,
                replayedStories = 0,
                comebacks = 0,
                marathons = 0,
                midnightCrossings = 0,
                longestSession = 0,
                longestSessionDate = "",
                bestDeathlessLevels = 0,
                maxOverlevelKill = 0,
                dishonorableKills = 0,
                respecs = 0,
                trades = 0,
                rareKills = 0,
                discovered = 0,
                auctionSales = 0,
                auctionBuys = 0,
                sessions = 0,
                restTime = 0,
                wildTime = 0,
                maxGoldTier = 0,
                maxBagTier = 0,
                maxHkTier = 0,
                maxDeathlessTier = 0,
                maxAnniversaryTier = 0,
                maxRecipeTier = 0,
                hasFirstEpic = false,
                hasFirstRareWeapon = false,
                hasFirstTrinket = false,
                hasFirstShoulder = false,
                hasFirstHelm = false,
                hasFirstTabard = false,
                hasFirstEnchant = false,
                hasFullRareGear = false,
                hasFirstFishing = false,
                hasFirstParty = false,
                hasFirstRaidGroup = false,
                hasFirstBgWin = false,
                hasFirstSummon = false,
                hasEdgeOfWorld = false,
                hasVisitedBank = false,
                hasFirstMailSent = false,
                hasFirstContested = false,
                hasFirstHostile = false,
                hasFirstTaxiUnlock = false,
                hasFirstMidnight = false,
                hasFirstReadyCheck = false,
                hasFirstRecipe = false,
                hasGiantSlayer = false,
                hasCoronation = false,
                hasFirstFlight = false,
                hasFirstCrossing = false,
                hasFirstCraft = false,
                hasFirstAuctionSale = false,
                hasFirstAuctionWin = false,
                zoneTime = {},
                logoutZones = {},
                fishingZones = {},
                unlockedFlightZones = {},
                timeBuckets = { dawn = 0, day = 0, evening = 0, latenight = 0 },
                activeDays = {},
                nemesis = {},
                pvpNemesis = {},
                companions = {},
                firstZones = {},
            },
            events = {},
        }
    end
    local j = AN.chardb.journey
    j.schema = 2
    j.preferredPov = j.preferredPov or "second_person"
    j.bookTagline = j.bookTagline or ""
    if j.notifyMilestones == nil then j.notifyMilestones = true end
    if j.exportDigest == nil then j.exportDigest = true end
    j.privacy = j.privacy or { anonymizeParty = false, hideRealm = false }
    j.seenZones = j.seenZones or {}
    j.seenItems = j.seenItems or {}
    j.seenReps = j.seenReps or {}
    j.seenPets = j.seenPets or {}
    j.seenHolidays = j.seenHolidays or {}
    j.seenBooks = j.seenBooks or {}
    j.seenBGs = j.seenBGs or {}
    j.seenRevenges = j.seenRevenges or {}
    j.seenBuffs = j.seenBuffs or {}
    j.seenLandmarks = j.seenLandmarks or {}
    j.seenReplays = j.seenReplays or {}
    j.seenTaxiZones = j.seenTaxiZones or {}
    j.summary = j.summary or {}
    j.summary.deaths = j.summary.deaths or 0
    j.summary.fallDeaths = j.summary.fallDeaths or 0
    j.summary.swimDeaths = j.summary.swimDeaths or 0
    j.summary.spiritHealer = j.summary.spiritHealer or 0
    j.summary.selfRevives = j.summary.selfRevives or 0
    j.summary.gearBroken = j.summary.gearBroken or 0
    j.summary.quests = j.summary.quests or 0
    j.summary.groupQuests = j.summary.groupQuests or 0
    j.summary.dungeons = j.summary.dungeons or 0
    j.summary.battlegrounds = j.summary.battlegrounds or 0
    j.summary.bgWins = j.summary.bgWins or 0
    j.summary.bgLosses = j.summary.bgLosses or 0
    j.summary.milestones = j.summary.milestones or 0
    j.summary.memos = j.summary.memos or 0
    j.summary.chapters = j.summary.chapters or 0
    j.summary.hearths = j.summary.hearths or 0
    j.summary.closeCalls = j.summary.closeCalls or 0
    j.summary.lastStandings = j.summary.lastStandings or 0
    j.summary.revenges = j.summary.revenges or 0
    j.summary.rescued = j.summary.rescued or 0
    j.summary.duelWins = j.summary.duelWins or 0
    j.summary.duelLosses = j.summary.duelLosses or 0
    j.summary.flights = j.summary.flights or 0
    j.summary.taxiNodes = j.summary.taxiNodes or 0
    j.summary.continentCrossings = j.summary.continentCrossings or 0
    j.summary.booksRead = j.summary.booksRead or 0
    j.summary.landmarks = j.summary.landmarks or 0
    j.summary.keysFound = j.summary.keysFound or 0
    j.summary.companionPets = j.summary.companionPets or 0
    j.summary.worldBuffs = j.summary.worldBuffs or 0
    j.summary.roll100 = j.summary.roll100 or 0
    j.summary.roll1 = j.summary.roll1 or 0
    j.summary.fishingTrips = j.summary.fishingTrips or 0
    j.summary.summons = j.summary.summons or 0
    j.summary.fatigueAlerts = j.summary.fatigueAlerts or 0
    j.summary.screenshots = j.summary.screenshots or 0
    j.summary.mailsSent = j.summary.mailsSent or 0
    j.summary.readyChecks = j.summary.readyChecks or 0
    j.summary.recipesLearned = j.summary.recipesLearned or 0
    j.summary.replayedStories = j.summary.replayedStories or 0
    j.summary.comebacks = j.summary.comebacks or 0
    j.summary.marathons = j.summary.marathons or 0
    j.summary.midnightCrossings = j.summary.midnightCrossings or 0
    j.summary.longestSession = j.summary.longestSession or 0
    j.summary.longestSessionDate = j.summary.longestSessionDate or ""
    j.summary.bestDeathlessLevels = j.summary.bestDeathlessLevels or 0
    j.summary.maxOverlevelKill = j.summary.maxOverlevelKill or 0
    j.summary.dishonorableKills = j.summary.dishonorableKills or 0
    j.summary.respecs = j.summary.respecs or 0
    j.summary.trades = j.summary.trades or 0
    j.summary.rareKills = j.summary.rareKills or 0
    j.summary.discovered = j.summary.discovered or 0
    j.summary.auctionSales = j.summary.auctionSales or 0
    j.summary.auctionBuys = j.summary.auctionBuys or 0
    j.summary.sessions = j.summary.sessions or 0
    j.summary.restTime = j.summary.restTime or 0
    j.summary.wildTime = j.summary.wildTime or 0
    j.summary.maxGoldTier = j.summary.maxGoldTier or 0
    j.summary.maxBagTier = j.summary.maxBagTier or 0
    j.summary.maxHkTier = j.summary.maxHkTier or 0
    j.summary.maxDeathlessTier = j.summary.maxDeathlessTier or 0
    j.summary.maxAnniversaryTier = j.summary.maxAnniversaryTier or 0
    j.summary.maxRecipeTier = j.summary.maxRecipeTier or 0
    j.summary.zoneTime = j.summary.zoneTime or {}
    j.summary.logoutZones = j.summary.logoutZones or {}
    j.summary.fishingZones = j.summary.fishingZones or {}
    j.summary.unlockedFlightZones = j.summary.unlockedFlightZones or {}
    j.summary.timeBuckets = j.summary.timeBuckets or { dawn = 0, day = 0, evening = 0, latenight = 0 }
    j.summary.activeDays = j.summary.activeDays or {}
    j.summary.nemesis = j.summary.nemesis or {}
    j.summary.pvpNemesis = j.summary.pvpNemesis or {}
    j.summary.companions = j.summary.companions or {}
    j.summary.firstZones = j.summary.firstZones or {}
    j.events = j.events or {}
    return j
end

function Journey:IsRecording()
    local j = self:GetData()
    return j and j.authorized == true and j.enabled == true
end

function Journey:UpdateProfile()
    local j = self:GetData()
    if not j then return end
    local name = (UnitName and UnitName("player")) or "?"
    local realm = (GetRealmName and GetRealmName()) or "?"
    local lv = (UnitLevel and UnitLevel("player")) or 1
    local raceLoc, raceEn = "", ""
    if UnitRace then raceLoc, raceEn = UnitRace("player") end
    local classLoc, classEn = "", ""
    if UnitClass then classLoc, classEn = UnitClass("player") end
    local sex = (UnitSex and UnitSex("player")) or 0
    local guild = (GetGuildInfo and GetGuildInfo("player")) or ""

    if not j.profile then
        j.profile = {
            name = name,
            realm = realm,
            faction = AN.GetPlayerFaction(),
            race = raceLoc or "",
            raceEn = raceEn or "",
            class = classLoc or "",
            classEn = classEn or "",
            sex = sex,
            guild = guild,
            startLevel = lv,
            currentLevel = lv,
            createdAt = time(),
        }
    else
        j.profile.name = name
        j.profile.realm = realm
        j.profile.faction = AN.GetPlayerFaction()
        j.profile.currentLevel = lv
        if guild ~= "" then j.profile.guild = guild end
    end
    -- Update account-level authorized family tree (read-only cross-character roster, respects privacy on export)
    if j.authorized and AN.db then
        AN.db.journeyFamily = AN.db.journeyFamily or {}
        local key = name .. "-" .. realm
        AN.db.journeyFamily[key] = {
            name = name,
            realm = realm,
            faction = AN.GetPlayerFaction(),
            race = raceLoc or "",
            class = classLoc or "",
            classEn = classEn or "",
            level = lv,
            updatedAt = time(),
        }
    end
end

local TOAST_SKIP_TYPES = {
    quest_done = true,
    death = true,
    level = true,
    zone_first = true,
    start = true,
    memo = true,
    chapter = true,
    story_replayed = true,
    screenshot = true,
}

local function FormatMilestoneKind(ev, isEn)
    local k = ev.kind or ""
    local nm = ev.name or ""
    if k == "first_epic" then return isEn and ("First Epic: " .. nm) or ("人生首件紫装：" .. nm)
    elseif k == "epic" then return isEn and ("Epic Loot: " .. nm) or ("获得史诗紫装：" .. nm)
    elseif k == "legendary" then return isEn and ("Legendary: " .. nm) or ("传说橙装：" .. nm)
    elseif k == "mount" then return isEn and ("New Mount: " .. nm) or ("喜提坐骑：" .. nm)
    elseif k == "companion_pet" then return isEn and ("Companion Pet: " .. nm) or ("小小旅伴：" .. nm)
    elseif k == "first_rare_weapon" then return isEn and ("First Blue Weapon: " .. nm) or ("人生首把蓝武：" .. nm)
    elseif k == "first_trinket" then return isEn and ("First Trinket: " .. nm) or ("首次挂上饰品：" .. nm)
    elseif k == "first_shoulder" then return isEn and ("First Shoulders: " .. nm) or ("人生第一副护肩：" .. nm)
    elseif k == "first_helm" then return isEn and ("First Helm: " .. nm) or ("人生第一顶头盔：" .. nm)
    elseif k == "first_tabard" then return isEn and ("First Tabard: " .. nm) or ("首次披上战袍：" .. nm)
    elseif k == "first_enchant" then return isEn and ("First Weapon Enchant: " .. nm) or ("神兵首次附魔：" .. nm)
    elseif k == "full_rare_gear" then return isEn and "Full Rare/Epic Core Gear!" or "全身蓝紫精良毕业！"
    elseif k == "big_bag" then return isEn and string.format("%d-Slot Big Bag", ev.slots or 14) or string.format("背上 %d 格大背包", ev.slots or 14)
    elseif k == "first_craft" then return isEn and ("First Craft: " .. nm) or ("工匠初次造物：" .. nm)
    elseif k == "crafted_rare" then return isEn and ("Crafted Rare: " .. nm) or ("亲手打造蓝装：" .. nm)
    elseif k == "crafted_epic" then return isEn and ("Crafted Epic: " .. nm) or ("亲手打造紫装：" .. nm)
    elseif k == "first_auction_sale" then return isEn and ("First AH Sale: " .. nm) or ("首笔拍卖成交：" .. nm)
    elseif k == "first_auction_win" then return isEn and ("First AH Purchase: " .. nm) or ("首件拍卖拍品：" .. nm)
    elseif k == "first_recipe" then return isEn and ("First Recipe: " .. nm) or ("学会首份配方：" .. nm)
    elseif k == "recipe_collector" then return isEn and string.format("Recipe Collector (%d)", ev.count or 50) or string.format("配方收藏家（%d 份）", ev.count or 50)
    elseif k == "wealth" then return isEn and string.format("Wealth Milestone: %dg", ev.gold or 1) or string.format("财富突破 %d 金", ev.gold or 1)
    elseif k == "broke" then return isEn and string.format("Big Spend (-%dg)", ev.spent or 0) or string.format("挥金如土（花费 %d 金）", ev.spent or 0)
    elseif k == "pet_named" then return isEn and ("Named Pet: " .. nm) or ("为战宠赐名：" .. nm)
    elseif k == "first_hk" then return isEn and "First Honorable Kill" or "首次荣誉击杀"
    elseif k == "hk_milestone" then return isEn and string.format("%d Honorable Kills", ev.count or 10) or string.format("荣誉击杀 %d 斩", ev.count or 10)
    elseif k == "deathless_streak" then return isEn and string.format("Deathless %d-Level Streak (Lv%d-%d)", ev.levels or 10, ev.fromLv or 1, ev.toLv or 10) or string.format("不死金身连升 %d 级（%d→%d）", ev.levels or 10, ev.fromLv or 1, ev.toLv or 10)
    elseif k == "first_party" then return isEn and string.format("First Full Party (%d)", ev.size or 5) or string.format("第一支满编小队（%d 人）", ev.size or 5)
    elseif k == "first_raid_group" then return isEn and string.format("First Raid Group (%d)", ev.size or 20) or string.format("首次加入大团远征（%d 人）", ev.size or 20)
    elseif k == "first_bg_win" then return isEn and ("First BG Victory: " .. nm) or ("战场凯旋首胜：" .. nm)
    elseif k == "first_bank" then return isEn and "First Visit to Capital Bank" or "首次踏入主城银行金库"
    elseif k == "bank_expand" then return isEn and string.format("Expanded Bank Vault (#%d)", ev.slots or 1) or string.format("扩建银行金库（第 %d 格）", ev.slots or 1)
    elseif k == "first_mail_sent" then return isEn and "Sent First Letter in Azeroth" or "首次鸿雁寄书"
    elseif k == "first_contested" then return isEn and "Entered Contested Territory" or "初入争夺领土"
    elseif k == "first_hostile" then return isEn and "Stepped into Hostile Territory" or "深入敌对领土"
    elseif k == "first_taxi_unlock" then return isEn and "Unlocked First Flight Path" or "首次徒步点亮飞行点"
    elseif k == "first_midnight" then return isEn and "Midnight Adventure Crossing" or "午夜守望者跨零点冒险"
    end
    return isEn and ("Milestone: " .. (nm ~= "" and nm or k)) or ("高光里程碑：" .. (nm ~= "" and nm or k))
end

local function FormatEventHuman(ev, isEn)
    local t = ev and ev.t or ""
    if t == "milestone" then return FormatMilestoneKind(ev, isEn)
    elseif t == "start" then return isEn and "Adventure Chronicle Begins" or "翻开个人冒险书扉页"
    elseif t == "chapter" then return isEn and ("Chapter: " .. (ev.title or "")) or ("【分章】《" .. (ev.title or "") .. "》")
    elseif t == "memo" then return isEn and ("Note: " .. (ev.note or "")) or ("手记：" .. (ev.note or ""))
    elseif t == "zone_first" then return isEn and ("First Entered " .. (ev.z or "")) or ("初次踏足 " .. (ev.z or ""))
    elseif t == "landmark" then return isEn and ("Landmark: " .. (ev.name or "")) or ("传奇地标打卡：" .. (ev.name or ""))
    elseif t == "level" then return isEn and string.format("Reached Level %d", ev.lv or 1) or string.format("升至 %d 级", ev.lv or 1)
    elseif t == "snapshot" then return isEn and string.format("Lv%d Portrait (%s)", ev.lv or 10, ev.weapon or "-") or string.format("%d 级留影（兵器：%s）", ev.lv or 10, ev.weapon or "-")
    elseif t == "coronation" then return isEn and "Level 60 Coronation Portrait!" or "60 级满级加冕全景留影！"
    elseif t == "weapon_farewell" then return isEn and string.format("Farewell %s -> %s (Lv%d-%d)", ev.old or "", ev.new or "", ev.fromLv or 1, ev.toLv or 1) or string.format("告别老兵器：%s → %s（%d→%d级）", ev.old or "", ev.new or "", ev.fromLv or 1, ev.toLv or 1)
    elseif t == "nemesis_revenge" then return isEn and string.format("Nemesis Revenge: %s (after %d deaths)", ev.name or "", ev.deathsBefore or 1) or string.format("宿敌复仇：斩杀 %s（此前阵亡 %d 次）", ev.name or "", ev.deathsBefore or 1)
    elseif t == "giant_slayer" then return isEn and string.format("Giant Slayer: %s (Lv%d vs Lv%d)", ev.name or "", ev.targetLv or 0, ev.lv or 1) or string.format("孤胆越级斩杀：%s（%d 级强敌）", ev.name or "", ev.targetLv or 0)
    elseif t == "rare_kill" then return isEn and ("Slain Rare: " .. (ev.name or "")) or ("手刃银龙稀有：" .. (ev.name or ""))
    elseif t == "close_call" then return isEn and string.format("Close Call! Survived at %d%% HP", ev.hp or 1) or string.format("九死一生！%d%% 丝血生还", ev.hp or 1)
    elseif t == "last_standing" then return isEn and string.format("Last Standing (%d allies down)", ev.allies or 1) or string.format("团灭孤胆幸存者（%d 位战友倒地）", ev.allies or 1)
    elseif t == "self_revive" then return isEn and "Defied Death (Soulstone / Reincarnation)" or "死而复生（灵魂石/先祖复生）"
    elseif t == "dungeon" then
        local bc = ev.bosses and #ev.bosses or 0
        return isEn and string.format("Dungeon: %s (%d bosses, %s)", ev.name or "", bc, FormatDurationShort(ev.dur or 0, true))
            or string.format("副本远征：%s（%d 首领 · %s）", ev.name or "", bc, FormatDurationShort(ev.dur or 0, false))
    elseif t == "bg_first" then return isEn and ("First Battleground: " .. (ev.name or "")) or ("首次踏入战场：" .. (ev.name or ""))
    elseif t == "first_crossing" then return isEn and string.format("First Sea Crossing: %s -> %s", ev.from or "", ev.to or "") or string.format("首次跨海远航：%s → %s", ev.from or "", ev.to or "")
    elseif t == "first_flight" then return isEn and string.format("First Flight: %s -> %s", ev.from or "", ev.to or "") or string.format("人生首航：%s → %s", ev.from or "", ev.to or "")
    elseif t == "first_summon" then return isEn and ("First Warlock Summon to " .. (ev.to or "?")) or ("首次术士拉人奇遇 → " .. (ev.to or "?"))
    elseif t == "first_ready_check" then return isEn and "First Raid Ready Check" or "首次大战就位确认号角"
    elseif t == "roll_luck" then
        if ev.roll == 100 then return isEn and ("Rolled 100!" .. (ev.item and (" (" .. ev.item .. ")") or "")) or ("天选 100 点欧皇！" .. (ev.item and ("（" .. ev.item .. "）") or "")) end
        return isEn and ("Rolled 1..." .. (ev.item and (" (" .. ev.item .. ")") or "")) or ("绝世 1 点非酋……" .. (ev.item and ("（" .. ev.item .. "）") or ""))
    elseif t == "world_buff" then return isEn and ("World Buff: " .. (ev.name or "")) or ("世界 Buff 荣光：" .. (ev.name or ""))
    elseif t == "fun_buff" then return isEn and ("Fun Transformation: " .. (ev.name or "")) or ("搞怪变身彩蛋：" .. (ev.name or ""))
    elseif t == "prof_spec" then return isEn and ("Craft Specialization: " .. (ev.name or "")) or ("工匠专精分支：" .. (ev.name or ""))
    elseif t == "class_milestone" then return isEn and ("Class Rite: " .. (ev.name or "")) or ("职业灵魂时刻：" .. (ev.name or ""))
    elseif t == "weapon_mastery" then return isEn and ("Weapon Mastery 300: " .. (ev.name or "")) or ("武器大师 300：" .. (ev.name or ""))
    elseif t == "weapon_trained" then return isEn and ("Trained New Weapon: " .. (ev.name or "")) or ("跨城拜师学艺：" .. (ev.name or ""))
    elseif t == "set_milestone" then return isEn and string.format("Set Bonus (%dpc): %s", ev.pieces or 2, ev.name or "") or string.format("套装共鸣（%d 件）：%s", ev.pieces or 2, ev.name or "")
    elseif t == "key_milestone" then return isEn and ("Classic Key: " .. (ev.name or "")) or ("旧世钥匙信物：" .. (ev.name or ""))
    elseif t == "profession" then return isEn and string.format("Profession: %s (%d)", ev.name or "", ev.rank or 1) or string.format("专业突破：%s（%d）", ev.name or "", ev.rank or 1)
    elseif t == "reputation" then return isEn and string.format("Reputation: %s (%s)", ev.faction or "", ev.standing or "") or string.format("声望里程碑：%s · %s", ev.faction or "", ev.standing or "")
    elseif t == "pvp_rank" then return isEn and string.format("PvP Rank %d: %s", ev.rank or 1, ev.title or "") or string.format("荣誉军衔晋升：R%d %s", ev.rank or 1, ev.title or "")
    elseif t == "guild" then
        if ev.action == "leave" then return isEn and ("Left Guild: " .. (ev.prev or "")) or ("告别公会：" .. (ev.prev or "")) end
        return isEn and ("Joined Guild: " .. (ev.name or "")) or ("加入公会：" .. (ev.name or ""))
    elseif t == "guild_promoted" then return isEn and string.format("Guild Promotion: %s (%s)", ev.rank or "", ev.guild or "") or string.format("公会晋升：%s（%s）", ev.rank or "", ev.guild or "")
    elseif t == "hearth" then return isEn and ("New Hearth Inn: " .. (ev.bind or "")) or ("炉石新家：" .. (ev.bind or ""))
    elseif t == "rescued" then return isEn and ("Resurrected by " .. (ev.by or "?")) or ("雪中送炭复活：" .. (ev.by or "?"))
    elseif t == "duel" then return isEn and string.format("Duel %s vs %s", ev.result == "win" and "Won" or "Lost", ev.vs or "?") or string.format("插旗切磋（%s）：vs %s", ev.result == "win" and "胜" or "负", ev.vs or "?")
    elseif t == "tavern_drunk" then return isEn and "Drunken Night at the Tavern" or "旅店微醺之夜"
    elseif t == "fishing_moment" then return isEn and "Peaceful Lakeside Fishing" or "暂别战火 · 湖畔垂钓"
    elseif t == "book_read" then return isEn and ("Read Lore Book: " .. (ev.title or "")) or ("翻阅艾泽拉斯古书：《" .. (ev.title or "") .. "》")
    elseif t == "holiday" then return isEn and ("Holiday: " .. (ev.name or "")) or ("艾泽拉斯节日：" .. (ev.name or ""))
    elseif t == "comeback" then return isEn and string.format("Returned after %d Days Away", ev.awayDays or 7) or string.format("阔别 %d 天重返艾泽拉斯", ev.awayDays or 7)
    elseif t == "marathon" then return isEn and string.format("Marathon Session (%s)", FormatDurationShort(ev.dur or 0, true)) or string.format("铁人长夜（连续 %s）", FormatDurationShort(ev.dur or 0, false))
    elseif t == "anniversary" then return isEn and string.format("%d-Day Journey Anniversary", ev.days or 30) or string.format("冒险启程 %d 天纪念日", ev.days or 30)
    elseif t == "edge_of_world" then return isEn and "Tested the Edge of the World (Fatigue)" or "试探世界尽头（疲劳海域）"
    elseif t == "screenshot" then return isEn and "Captured a Screenshot Memory" or "定格了一张截图记忆"
    elseif t == "story_replayed" then return isEn and ("Replayed Tale: " .. (ev.title or "")) or ("驻足重听故事：《" .. (ev.title or "") .. "》")
    elseif t == "spirit_healer" then return isEn and "Resurrected at Spirit Healer" or "向灵魂医者低头（虚弱复活）"
    elseif t == "gear_broken" then return isEn and ("Gear Broken: " .. (ev.item or "")) or ("铠甲崩裂破甲：" .. (ev.item or ""))
    elseif t == "respec" then return isEn and string.format("Talent Respec (%d pts)", ev.prev or 0) or string.format("洗点重塑天赋（重置 %d 点）", ev.prev or 0)
    elseif t == "dishonorable_kill" then return isEn and "Dishonorable Kill Stain" or "背负非荣誉印记"
    elseif t == "death" then
        local extra = ev.cause == "fall" and (isEn and " [Fall]" or "（高空坠落）") or (ev.cause == "swim" and (isEn and " [Drown]" or "（溺水）") or "")
        local cnt = (ev.cnt and ev.cnt > 1) and (" ×" .. ev.cnt) or ""
        return isEn and ("Fallen to " .. (ev.k or "?") .. cnt .. extra) or ("阵亡于 " .. (ev.k or "未知强敌") .. cnt .. extra)
    elseif t == "quest_done" then
        return isEn and ("Completed Quest #" .. tostring(ev.qid or "")) or ("完成任务 #" .. tostring(ev.qid or ""))
    end
    return t
end

local function PushEvent(j, ev)
    local list = j.events
    if #list >= CFG.MAX_EVENTS then
        -- Preserve rare narrative anchors; trim oldest routine quest/death entry if ever over cap
        local dropIdx = nil
        for i = 1, #list do
            local tt = list[i].t
            if tt == "quest_done" or tt == "death" then
                dropIdx = i
                break
            end
        end
        if dropIdx then
            table.remove(list, dropIdx)
        else
            table.remove(list, 1)
        end
    end
    list[#list + 1] = ev
    -- Soft warm-gold chat whisper for rare narrative highlights (never spams routine quests/deaths/levels)
    if j.notifyMilestones ~= false and ev and not TOAST_SKIP_TYPES[ev.t] then
        local isEn = (AN.UI_LOCALE == "enUS")
        local desc = FormatEventHuman(ev, isEn)
        if desc and desc ~= "" then
            local prefix = isEn and "|cffe6b34d[Chronicle]|r " or "|cffe6b34d[冒险书]|r "
            local lead = isEn and "Recorded: " or "已执笔记下："
            if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
                DEFAULT_CHAT_FRAME:AddMessage(prefix .. "|cffdfd3b8" .. lead .. "|r|cfff8e09e" .. desc .. "|r")
            end
        end
    end
end

function Journey:BuildTimelineText(maxItems)
    local j = self:GetData()
    local isEn = (AN.UI_LOCALE == "enUS")
    if not j or not j.events or #j.events == 0 then
        return isEn
            and "|cff9b8c70No memories recorded yet. Set out across Azeroth — milestones, boss kills, notes, and chapters will appear here live!|r"
            or "|cff9b8c70暂未落笔任何回忆。踏上艾泽拉斯旅途吧——每一步高光、首领远征、亲笔手记与分章书签都会实时浮现于此！|r"
    end
    local limit = maxItems or 40
    local lines = {}
    -- First pass: prioritize non-quest highlights; fallback includes quest_done if character is brand new
    local includeRoutineQuests = (#j.events <= 12)
    for i = #j.events, 1, -1 do
        local ev = j.events[i]
        if ev and (includeRoutineQuests or ev.t ~= "quest_done") then
            local tsStr = ev.ts and date("%m-%d %H:%M", ev.ts) or ""
            local lvStr = ev.lv and ("Lv" .. tostring(ev.lv)) or ""
            local loc = ev.z or ""
            local head = (loc ~= "") and string.format("%s %s · %s", tsStr, lvStr, loc) or string.format("%s %s", tsStr, lvStr)
            local body = FormatEventHuman(ev, isEn)
            local color = (ev.t == "chapter" or ev.t == "coronation") and "|cffffd25a"
                or (ev.t == "memo" and "|cff8fe0a8" or (ev.t == "death" and "|cffd88070" or "|cfff0e6d2"))
            lines[#lines + 1] = "|cff9e8458[" .. head .. "]|r " .. color .. body .. "|r"
            if #lines >= limit then break end
        end
    end
    if #lines == 0 then
        for i = #j.events, math.max(1, #j.events - 14), -1 do
            local ev = j.events[i]
            if ev then
                local tsStr = ev.ts and date("%m-%d %H:%M", ev.ts) or ""
                lines[#lines + 1] = "|cff9e8458[" .. tsStr .. "]|r |cfff0e6d2" .. FormatEventHuman(ev, isEn) .. "|r"
            end
        end
    end
    return table.concat(lines, "\n")
end

local function TouchCompanions(j, party)
    if not party then return end
    local comp = j.summary.companions
    for i = 1, #party do
        local n = party[i]
        comp[n] = (comp[n] or 0) + 1
    end
end

function Journey:RecordZoneFirst()
    if not self:IsRecording() then return end
    local j = self:GetData()
    local inInst = IsInInstance and IsInInstance()
    if inInst then return end
    local z, sub, mapId = GetZoneInfo()
    if not z or z == "" then return end
    if j.seenZones[z] then return end
    j.seenZones[z] = true
    j.summary.firstZones[#j.summary.firstZones + 1] = z
    PushEvent(j, {
        t = "zone_first",
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
        mapId = mapId > 0 and mapId or nil,
    })
end

function Journey:FlushActiveDungeon()
    local d = self.activeDungeon
    self.activeDungeon = nil
    if not d then return end
    local j = self:GetData()
    if not j or not j.authorized then return end
    local dur = math.max(0, time() - (d.startedAt or time()))
    local bossCount = d.bosses and #d.bosses or 0
    if dur < 120 and bossCount == 0 and (d.deaths or 0) == 0 then
        return -- ignore brief accidental portal steps / resets
    end
    j.summary.dungeons = (j.summary.dungeons or 0) + 1
    TouchCompanions(j, d.party)
    PushEvent(j, {
        t = "dungeon",
        ts = d.startedAt or time(),
        lv = d.lv or ((UnitLevel and UnitLevel("player")) or 1),
        name = d.name,
        instType = d.instType,
        dur = dur,
        deaths = (d.deaths and d.deaths > 0) and d.deaths or nil,
        bosses = bossCount > 0 and d.bosses or nil,
        party = d.party,
    })
end

function Journey:CheckInstanceTransition()
    if not self:IsRecording() then return end
    local inInst, instType = false, "none"
    if IsInInstance then inInst, instType = IsInInstance() end
    if inInst and (instType == "party" or instType == "raid") then
        RT.inActiveBgName = nil
        local instName = (GetInstanceInfo and GetInstanceInfo()) or (GetRealZoneText and GetRealZoneText()) or "?"
        if self.activeDungeon and self.activeDungeon.name ~= instName then
            self:FlushActiveDungeon()
        end
        if not self.activeDungeon then
            self.activeDungeon = {
                name = instName,
                instType = instType,
                startedAt = time(),
                lv = (UnitLevel and UnitLevel("player")) or 1,
                party = SnapshotPartyNames(instType == "raid" and 10 or 4),
                bosses = {},
                deaths = 0,
            }
        end
    elseif inInst and instType == "pvp" then
        if self.activeDungeon then
            self:FlushActiveDungeon()
        end
        local okI, instName = pcall(GetInstanceInfo or function() return nil end)
        local bgName = (okI and SafeStr(instName)) or SafeStr(GetRealZoneText and GetRealZoneText()) or "?"
        if RT.inActiveBgName ~= bgName then
            RT.inActiveBgName = bgName
            RT.bgOutcomeLogged = false
            local j = self:GetData()
            if j then
                j.summary.battlegrounds = (j.summary.battlegrounds or 0) + 1
                if not j.seenBGs[bgName] then
                    j.seenBGs[bgName] = true
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "bg_first",
                        name = bgName,
                        ts = time(),
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                    })
                    AN.Debug("冒险日志记录首次踏入战场：%s", bgName)
                end
            end
        end
    else
        RT.inActiveBgName = nil
        RT.bgOutcomeLogged = false
        if self.activeDungeon then
            self:FlushActiveDungeon()
        end
        self:RecordZoneFirst()
    end
    self:CheckFirstParty()
    self:CheckFirstRaidGroup()
end

function Journey:CheckHearthBind(silentInit)
    if not self:IsRecording() then return end
    local j = self:GetData()
    local bind = GetBindLocation and GetBindLocation()
    if not bind or bind == "" then return end
    if not j.lastBindLoc then
        j.lastBindLoc = bind
        if silentInit then return end
    elseif j.lastBindLoc == bind then
        return
    else
        j.lastBindLoc = bind
    end
    local z, sub = GetZoneInfo()
    j.summary.hearths = (j.summary.hearths or 0) + 1
    PushEvent(j, {
        t = "hearth",
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
        bind = bind,
    })
    AN.Debug("冒险日志记录炉石迁徙：%s", bind)
end

function Journey:CheckMoneyMilestone(silentInit)
    if not self:IsRecording() or not GetMoney then return end
    local j = self:GetData()
    local copper = GetMoney() or 0
    local gold = copper / 10000
    local curTier = 0
    for i = 1, #CFG.GOLD_TIERS do
        if gold >= CFG.GOLD_TIERS[i] then curTier = i end
    end
    if silentInit or RT.lastMoney == nil then
        RT.lastMoney = copper
        if curTier > (j.summary.maxGoldTier or 0) then
            j.summary.maxGoldTier = curTier
        end
        return
    end
    local now = time()
    local z, sub = GetZoneInfo()
    local lv = (UnitLevel and UnitLevel("player")) or 1

    if curTier > (j.summary.maxGoldTier or 0) then
        j.summary.maxGoldTier = curTier
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "milestone",
            kind = "wealth",
            gold = CFG.GOLD_TIERS[curTier],
            ts = now,
            lv = lv,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录财富里程碑：%d 金", CFG.GOLD_TIERS[curTier])
    elseif RT.lastMoney >= 500000 and copper <= RT.lastMoney * 0.20 and (now - RT.lastBrokeAt) >= CFG.BROKE_COOLDOWN then
        -- Spent >= 80% of savings (at least 50g -> e.g. buying mount/epic craft!)
        RT.lastBrokeAt = now
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "milestone",
            kind = "broke",
            spent = math.floor((RT.lastMoney - copper) / 10000),
            left = math.floor(copper / 10000),
            ts = now,
            lv = lv,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录挥金如土时刻：花费 %d 金", math.floor((RT.lastMoney - copper) / 10000))
    end
    RT.lastMoney = copper
end

function Journey:CheckGuildChange(silentInit)
    RT.guildCheckPending = false
    if not self:IsRecording() or not GetGuildInfo then return end
    local j = self:GetData()
    local inGuild = IsInGuild and IsInGuild()
    local gName, gRankName, gRankIdx = GetGuildInfo("player")
    gName = SafeStr(gName) or ""
    gRankName = SafeStr(gRankName) or ""
    gRankIdx = SafeNum(gRankIdx)
    if inGuild and gName == "" then
        return -- guild name not cached from server yet; wait for next update
    end
    if j.lastGuild == nil then
        j.lastGuild = gName
        j.lastGuildRankIdx = (gName ~= "") and gRankIdx or nil
        if silentInit then return end
    end
    if gName == j.lastGuild then
        -- Same guild: detect guild rank promotion (lower index = higher rank in WoW; 0 = Guild Master)
        if gName ~= "" and gRankIdx ~= nil then
            if j.lastGuildRankIdx == nil or silentInit then
                j.lastGuildRankIdx = gRankIdx
            elseif gRankIdx < j.lastGuildRankIdx then
                j.lastGuildRankIdx = gRankIdx
                local z, sub = GetZoneInfo()
                j.summary.milestones = (j.summary.milestones or 0) + 1
                PushEvent(j, {
                    t = "guild_promoted",
                    guild = gName,
                    rank = gRankName,
                    rankIndex = gRankIdx,
                    isGM = (gRankIdx == 0) or nil,
                    ts = time(),
                    lv = (UnitLevel and UnitLevel("player")) or 1,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录公会晋升：%s -> %s (#%d)", gName, gRankName, gRankIdx)
            else
                j.lastGuildRankIdx = gRankIdx
            end
        end
        return
    end
    local prev = j.lastGuild
    j.lastGuild = gName
    j.lastGuildRankIdx = (gName ~= "") and gRankIdx or nil
    if j.profile then j.profile.guild = gName end
    local action = (gName == "") and "leave" or ((prev == "") and "join" or "change")
    local z, sub = GetZoneInfo()
    PushEvent(j, {
        t = "guild",
        action = action,
        name = gName ~= "" and gName or nil,
        prev = prev ~= "" and prev or nil,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录公会变迁 [%s]：%s", action, gName ~= "" and gName or prev)
end

function Journey:CheckProfessions(silentInit)
    RT.skillCheckPending = false
    if not self:IsRecording() or not GetNumSkillLines or not GetSkillLineInfo then return end
    local j = self:GetData()
    local isFirstSnap = (j.seenSkills == nil)
    if isFirstSnap then j.seenSkills = {} end
    local section = nil
    local num = GetNumSkillLines() or 0
    local z, sub = GetZoneInfo()
    local lv = (UnitLevel and UnitLevel("player")) or 1

    for i = 1, num do
        local name, isHeader, _, rank = GetSkillLineInfo(i)
        if isHeader then
            if name and CFG.PROF_HEADERS[name] then
                section = "prof"
            elseif name and CFG.WEAPON_HEADERS[name] then
                section = "weapon"
            else
                section = nil
            end
        elseif section == "prof" and name and name ~= "" and rank and rank > 0 then
            local tier = 0
            for ti = 1, #CFG.PROF_TIERS do
                if rank >= CFG.PROF_TIERS[ti] then tier = CFG.PROF_TIERS[ti] end
            end
            local prevTier = j.seenSkills[name] or 0
            if tier > prevTier then
                j.seenSkills[name] = tier
                if not isFirstSnap and not silentInit then
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "profession",
                        name = name,
                        rank = tier,
                        ts = time(),
                        lv = lv,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录专业突破：%s (%d)", name, tier)
                end
            end
        elseif section == "weapon" and name and name ~= "" and rank and rank > 0 then
            local learnKey = "wep_learn_" .. name
            if not j.seenSkills[learnKey] then
                j.seenSkills[learnKey] = true
                if not isFirstSnap and not silentInit then
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "weapon_trained",
                        name = name,
                        ts = time(),
                        lv = lv,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录拜师学艺新武器：%s", name)
                end
            end
            if rank >= 300 then
                local wkey = "wep_" .. name
                if not j.seenSkills[wkey] then
                    j.seenSkills[wkey] = 300
                    if not isFirstSnap and not silentInit then
                        j.summary.milestones = (j.summary.milestones or 0) + 1
                        PushEvent(j, {
                            t = "weapon_mastery",
                            name = name,
                            rank = 300,
                            ts = time(),
                            lv = lv,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                        })
                        AN.Debug("冒险日志记录武器大师满级：%s (300)", name)
                    end
                end
            end
        end
    end
end

function Journey:FlushZoneTime()
    if not self:IsRecording() then return end
    local j = self:GetData()
    local now = time()
    if RT.currentZoneName and RT.currentZoneName ~= "" and RT.currentZoneEnteredAt > 0 then
        local delta = math.min(math.max(0, now - RT.currentZoneEnteredAt), 14400)
        if delta >= 5 then
            j.summary.zoneTime[RT.currentZoneName] = (j.summary.zoneTime[RT.currentZoneName] or 0) + delta
            local b = GetTimeBucket()
            j.summary.timeBuckets[b] = (j.summary.timeBuckets[b] or 0) + delta
            if RT.currentWasResting then
                j.summary.restTime = (j.summary.restTime or 0) + delta
            else
                j.summary.wildTime = (j.summary.wildTime or 0) + delta
            end
        end
    end
    local z = (GetRealZoneText and GetRealZoneText()) or ""
    if z ~= "" then RT.currentZoneName = z end
    RT.currentWasResting = (IsResting and IsResting()) and true or false
    RT.currentZoneEnteredAt = now
    j.lastSeenAt = now

    local today = date("%Y-%m-%d")
    j.summary.activeDays[today] = true

    -- Midnight crossing detection (crossed 00:00 while actively playing!)
    if RT.sessionDateStr and RT.sessionDateStr ~= today then
        RT.sessionDateStr = today
        j.summary.midnightCrossings = (j.summary.midnightCrossings or 0) + 1
        if not j.summary.hasFirstMidnight then
            j.summary.hasFirstMidnight = true
            local mz, msub = GetZoneInfo()
            j.summary.milestones = (j.summary.milestones or 0) + 1
            PushEvent(j, {
                t = "milestone",
                kind = "first_midnight",
                date = today,
                ts = now,
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = mz,
                sub = msub ~= "" and msub or nil,
            })
            AN.Debug("冒险日志记录午夜守望者跨零点：%s", today)
        end
    elseif not RT.sessionDateStr then
        RT.sessionDateStr = today
    end

    -- Longest continuous session & 4h+ marathon night detection
    if RT.sessionStartAt > 0 then
        local dur = math.max(0, now - RT.sessionStartAt)
        if dur <= 86400 and dur > (j.summary.longestSession or 0) then
            j.summary.longestSession = dur
            j.summary.longestSessionDate = today
        end
        if dur >= 14400 and dur <= 86400 and (now - (j.lastMarathonAt or 0)) >= (7 * 86400) then
            j.lastMarathonAt = now
            local mz, msub = GetZoneInfo()
            j.summary.marathons = (j.summary.marathons or 0) + 1
            j.summary.milestones = (j.summary.milestones or 0) + 1
            PushEvent(j, {
                t = "marathon",
                dur = dur,
                ts = now,
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = mz,
                sub = msub ~= "" and msub or nil,
            })
            AN.Debug("冒险日志记录铁人长夜（连续 %.1f 小时）", dur / 3600)
        end
    end
end

function Journey:RecordDecadeSnapshot(lv)
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j then return end
    local z, sub = GetZoneInfo()
    local wep = GetSlotItemNameSafe(16)
    local talents = GetTalentSummarySafe()
    local gold = GetMoney and math.floor((GetMoney() or 0) / 10000) or 0
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "snapshot",
        lv = lv,
        weapon = wep,
        talents = talents,
        gold = gold,
        z = z,
        sub = sub ~= "" and sub or nil,
        ts = time(),
    })
    AN.Debug("冒险日志记录十级留影 Lv%d（武器=%s，天赋=%s）", lv, tostring(wep or "-"), tostring(talents or "-"))
end

function Journey:CheckFirstTrinket(silentInit)
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j or j.summary.hasFirstTrinket then return end
    local t1 = GetSlotItemNameSafe(13)
    local t2 = GetSlotItemNameSafe(14)
    local found = t1 or t2
    if not found then return end
    j.summary.hasFirstTrinket = true
    if silentInit then return end
    local z, sub = GetZoneInfo()
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "milestone",
        kind = "first_trinket",
        name = found,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录首次挂上饰品：%s", found)
end

function Journey:CheckHoliday()
    if not self:IsRecording() then return end
    local hid, hzh, hen, yr = GetActiveHoliday()
    if not hid then return end
    local j = self:GetData()
    local key = hid .. "_" .. yr
    if not j or j.seenHolidays[key] then return end
    j.seenHolidays[key] = true
    local z, sub = GetZoneInfo()
    local isEn = (AN.GetEffectiveLocale and AN.GetEffectiveLocale() == "enUS")
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "holiday",
        id = hid,
        name = isEn and hen or hzh,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录艾泽拉斯节日印记：%s", isEn and hen or hzh)
end

function Journey:CheckContinentCrossing()
    if not self:IsRecording() then return end
    local contId, contName = GetCurrentContinentSafe()
    if not contId then return end
    local j = self:GetData()
    if not j then return end
    if j.lastContinent == nil then
        j.lastContinent = contId
        j.lastContinentName = contName
        return
    end
    if j.lastContinent == contId then return end
    local prevName = j.lastContinentName or tostring(j.lastContinent)
    j.lastContinent = contId
    j.lastContinentName = contName
    j.summary.continentCrossings = (j.summary.continentCrossings or 0) + 1
    if not j.summary.hasFirstCrossing then
        j.summary.hasFirstCrossing = true
        local z, sub = GetZoneInfo()
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "first_crossing",
            from = prevName,
            to = contName,
            z = z,
            sub = sub ~= "" and sub or nil,
            lv = (UnitLevel and UnitLevel("player")) or 1,
            ts = time(),
        })
        AN.Debug("冒险日志记录首次跨大陆远航：%s -> %s", prevName, contName)
    end
end

function Journey:CheckBigBag(silentInit)
    RT.bagCheckPending = false
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j or (j.summary.maxBagTier or 0) >= 18 then return end
    local getSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not getSlots then return end
    local maxSlots = 0
    for bag = 1, 4 do
        local ok, n = pcall(getSlots, bag)
        n = ok and SafeNum(n) or 0
        if n > maxSlots then maxSlots = n end
    end
    local tier = 0
    for i = 1, #CFG.BAG_TIERS do
        if maxSlots >= CFG.BAG_TIERS[i] then tier = CFG.BAG_TIERS[i] end
    end
    if tier > (j.summary.maxBagTier or 0) then
        j.summary.maxBagTier = tier
        if not silentInit then
            local z, sub = GetZoneInfo()
            j.summary.milestones = (j.summary.milestones or 0) + 1
            PushEvent(j, {
                t = "milestone",
                kind = "big_bag",
                slots = tier,
                ts = time(),
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = z,
                sub = sub ~= "" and sub or nil,
            })
            AN.Debug("冒险日志记录背上大背包：%d 格", tier)
        end
    end
end

function Journey:CheckTalentRespec(silentInit)
    RT.talentCheckPending = false
    if not self:IsRecording() then return end
    local _, total = GetTalentSummarySafe()
    if total == nil then return end
    local j = self:GetData()
    if not j then return end
    if j.lastTalentPoints == nil or silentInit then
        j.lastTalentPoints = total
        return
    end
    local prev = j.lastTalentPoints
    j.lastTalentPoints = total
    local now = time()
    if prev >= 10 and total == 0 and (now - RT.lastRespecAt) >= 60 then
        RT.lastRespecAt = now
        local z, sub = GetZoneInfo()
        j.summary.respecs = (j.summary.respecs or 0) + 1
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "respec",
            prev = prev,
            ts = now,
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录洗点重塑天赋（重置 %d 点）", prev)
    end
end

function Journey:RecordBookRead()
    if not self:IsRecording() or not ItemTextGetItem then return end
    local ok, rawTitle = pcall(ItemTextGetItem)
    local title = ok and SafeStr(rawTitle) or nil
    if not title then return end
    title = title:gsub("^%s+", ""):gsub("%s+$", "")
    if title == "" then return end
    local j = self:GetData()
    if not j or j.seenBooks[title] then return end
    j.seenBooks[title] = true
    local z, sub = GetZoneInfo()
    j.summary.booksRead = (j.summary.booksRead or 0) + 1
    PushEvent(j, {
        t = "book_read",
        title = title,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录艾泽拉斯藏书家：《%s》", title)
end

function Journey:CheckClassicKeys(silentInit)
    if not self:IsRecording() then return end
    local getCount = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not getCount then return end
    local j = self:GetData()
    if not j then return end
    local isFirstSnap = (j.seenKeys == nil)
    if isFirstSnap then j.seenKeys = {} end
    local isEn = (AN.GetEffectiveLocale and AN.GetEffectiveLocale() == "enUS")
    local z, sub = GetZoneInfo()
    local lv = (UnitLevel and UnitLevel("player")) or 1
    for i = 1, #CLASSIC_KEY_ITEMS do
        local item = CLASSIC_KEY_ITEMS[i]
        if not j.seenKeys[item.id] then
            local ok, cnt = pcall(getCount, item.id, false)
            cnt = ok and SafeNum(cnt) or 0
            if cnt > 0 then
                j.seenKeys[item.id] = true
                if not isFirstSnap and not silentInit then
                    local iName = nil
                    if C_Item and C_Item.GetItemNameByID then
                        local okN, nm = pcall(C_Item.GetItemNameByID, item.id)
                        iName = okN and SafeStr(nm) or nil
                    elseif GetItemInfo then
                        local okN, nm = pcall(GetItemInfo, item.id)
                        iName = okN and SafeStr(nm) or nil
                    end
                    iName = iName or (isEn and item.en or item.zh)
                    j.summary.keysFound = (j.summary.keysFound or 0) + 1
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "key_milestone",
                        id = item.id,
                        name = iName,
                        ts = time(),
                        lv = lv,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录经典地下城钥匙/信物：%s", iName)
                end
            end
        end
    end
end

function Journey:CheckSpecialAuras(silentInit)
    RT.auraCheckPending = false
    if not self:IsRecording() then return end
    if InCombatLockdown and InCombatLockdown() then return end
    local j = self:GetData()
    if not j then return end

    -- Fast O(1) lookup via C_UnitAuras; fallback builds single buff set in one pass
    local activeSet = nil
    local useNewApi = (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID ~= nil)
    if not useNewApi and UnitBuff then
        activeSet = {}
        for i = 1, 40 do
            local ok, name, _, _, _, _, _, _, _, _, sid = pcall(UnitBuff, "player", i)
            if not ok or not IsSafeVal(name) or not name then break end
            sid = SafeNum(sid)
            if sid then activeSet[sid] = true end
        end
    end
    local function HasBuff(sid)
        if useNewApi then
            local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, sid)
            return ok and type(aura) == "table"
        end
        return activeSet and activeSet[sid] == true
    end

    local now = time()
    local z, sub = GetZoneInfo()
    local lv = (UnitLevel and UnitLevel("player")) or 1

    for i = 1, #WORLD_BUFF_SPELLS do
        local wb = WORLD_BUFF_SPELLS[i]
        if (now - (RT.lastBuffSeenAt[wb.key] or 0)) >= CFG.WORLD_BUFF_COOLDOWN and HasBuff(wb.sid) then
            RT.lastBuffSeenAt[wb.key] = now
            if not silentInit then
                j.summary.worldBuffs = (j.summary.worldBuffs or 0) + 1
                if not j.seenBuffs[wb.key] then
                    j.seenBuffs[wb.key] = true
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    local sName = GetSpellNameSafe(wb.sid)
                    PushEvent(j, {
                        t = "world_buff",
                        key = wb.key,
                        spellId = wb.sid,
                        name = sName,
                        ts = now,
                        lv = lv,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录世界 Buff 荣光：%s", sName)
                end
            end
        end
    end

    for i = 1, #FUN_BUFF_SPELLS do
        local fb = FUN_BUFF_SPELLS[i]
        if not j.seenBuffs[fb.key] and HasBuff(fb.sid) then
            j.seenBuffs[fb.key] = true
            if not silentInit then
                j.summary.milestones = (j.summary.milestones or 0) + 1
                local sName = GetSpellNameSafe(fb.sid)
                PushEvent(j, {
                    t = "fun_buff",
                    key = fb.key,
                    spellId = fb.sid,
                    name = sName,
                    ts = now,
                    lv = lv,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录趣味变身彩蛋：%s", sName)
            end
        end
    end
end

function Journey:CheckGearMilestones(silentInit, changedSlot)
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j then return end
    local s = j.summary
    local z, sub = GetZoneInfo()
    local lv = (UnitLevel and UnitLevel("player")) or 1
    local now = time()

    -- First Shoulder (3), First Helm (1), First Tabard (19)
    local slotChecks = {
        { slot = 3,  flag = "hasFirstShoulder", kind = "first_shoulder" },
        { slot = 1,  flag = "hasFirstHelm",     kind = "first_helm" },
        { slot = 19, flag = "hasFirstTabard",   kind = "first_tabard" },
    }
    for i = 1, #slotChecks do
        local c = slotChecks[i]
        if not s[c.flag] and (not changedSlot or changedSlot == c.slot) then
            local nm = GetSlotItemNameSafe(c.slot)
            if nm then
                s[c.flag] = true
                if not silentInit then
                    s.milestones = (s.milestones or 0) + 1
                    PushEvent(j, {
                        t = "milestone",
                        kind = c.kind,
                        name = nm,
                        ts = now,
                        lv = lv,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录着装成人礼 [%s]：%s", c.kind, nm)
                end
            end
        end
    end

    -- First Permanent Main-Hand Weapon Enchant
    if not s.hasFirstEnchant and (not changedSlot or changedSlot == 16) and GetInventoryItemLink then
        local ok, link = pcall(GetInventoryItemLink, "player", 16)
        link = ok and SafeStr(link) or nil
        if link then
            local enchId = tonumber(link:match("|Hitem:%d+:(%d+):"))
            if enchId and enchId > 0 then
                s.hasFirstEnchant = true
                if not silentInit then
                    local wepName = link:match("|h%[(.-)%]|h") or ""
                    s.milestones = (s.milestones or 0) + 1
                    PushEvent(j, {
                        t = "milestone",
                        kind = "first_enchant",
                        name = wepName,
                        enchantId = enchId,
                        ts = now,
                        lv = lv,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录神兵首次附魔：%s (#%d)", wepName, enchId)
                end
            end
        end
    end

    -- Full Rare/Epic Core Gear Graduation (Lv >= 45)
    if not s.hasFullRareGear and lv >= 45 and GetInventoryItemQuality then
        local allRare = true
        for i = 1, #CFG.CORE_GEAR_SLOTS do
            local okQ, q = pcall(GetInventoryItemQuality, "player", CFG.CORE_GEAR_SLOTS[i])
            q = okQ and SafeNum(q) or 0
            if q < 3 then
                allRare = false
                break
            end
        end
        if allRare then
            s.hasFullRareGear = true
            if not silentInit then
                s.milestones = (s.milestones or 0) + 1
                PushEvent(j, {
                    t = "milestone",
                    kind = "full_rare_gear",
                    ts = now,
                    lv = lv,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录一身精良蓝紫毕业装")
            end
        end
    end

    -- Weapon Farewell (replacing a beloved main-hand weapon carried >= 6 levels or >= 7 days; ignores fishing poles)
    if (not changedSlot or changedSlot == 16) and GetInventoryItemLink and GetItemInfoInstant then
        local okL, link = pcall(GetInventoryItemLink, "player", 16)
        link = okL and SafeStr(link) or nil
        if link then
            local itemID = tonumber(link:match("|Hitem:(%d+):"))
            if itemID then
                local _, _, _, _, _, classID, subClassID = GetItemInfoInstant(itemID)
                local isFishingPole = (classID == 2 and subClassID == 20)
                if classID == 2 and not isFishingPole then
                    local wepName = link:match("|h%[(.-)%]|h") or ("item:" .. tostring(itemID))
                    if not j.mainHand then
                        j.mainHand = { id = itemID, name = wepName, lv = lv, ts = now }
                    elseif j.mainHand.id ~= itemID then
                        local old = j.mainHand
                        if not silentInit then
                            local lvSpan = lv - (old.lv or lv)
                            local daySpan = math.floor(math.max(0, now - (old.ts or now)) / 86400)
                            if lvSpan >= 6 or daySpan >= 7 then
                                s.milestones = (s.milestones or 0) + 1
                                PushEvent(j, {
                                    t = "weapon_farewell",
                                    old = old.name,
                                    new = wepName,
                                    fromLv = old.lv or lv,
                                    toLv = lv,
                                    days = daySpan,
                                    ts = now,
                                    lv = lv,
                                    z = z,
                                    sub = sub ~= "" and sub or nil,
                                })
                                AN.Debug("冒险日志记录告别老兵器：%s -> %s（陪伴 %d 级 / %d 天）", old.name, wepName, lvSpan, daySpan)
                            end
                        end
                        j.mainHand = { id = itemID, name = wepName, lv = lv, ts = now }
                    end
                end
            end
        end
    end

    -- Classic Armor/Weapon Set Bonus Resonance (2 / 4 / 6 / 8 pieces via native GetItemInfo setID, zero tooltip scan)
    if GetInventoryItemLink and GetItemInfo then
        local isFirstSetSnap = (j.seenSets == nil)
        if isFirstSetSnap then j.seenSets = {} end
        local counts = {}
        for i = 1, #CFG.SET_SCAN_SLOTS do
            local okL, link = pcall(GetInventoryItemLink, "player", CFG.SET_SCAN_SLOTS[i])
            link = okL and SafeStr(link) or nil
            if link then
                local okI, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, setID = pcall(GetItemInfo, link)
                setID = okI and SafeNum(setID) or nil
                if setID and setID > 0 then
                    counts[setID] = (counts[setID] or 0) + 1
                end
            end
        end
        for setID, cnt in pairs(counts) do
            local tier = 0
            for ti = 1, #CFG.SET_TIERS do
                if cnt >= CFG.SET_TIERS[ti] then tier = CFG.SET_TIERS[ti] end
            end
            if tier > (j.seenSets[setID] or 0) then
                j.seenSets[setID] = tier
                if not isFirstSetSnap and not silentInit then
                    local setName = nil
                    if C_Item and C_Item.GetItemSetInfo then
                        local okS, nm = pcall(C_Item.GetItemSetInfo, setID)
                        setName = okS and SafeStr(nm) or nil
                    elseif GetItemSetInfo then
                        local okS, nm = pcall(GetItemSetInfo, setID)
                        setName = okS and SafeStr(nm) or nil
                    end
                    setName = setName or ("Set #" .. tostring(setID))
                    s.milestones = (s.milestones or 0) + 1
                    PushEvent(j, {
                        t = "set_milestone",
                        setId = setID,
                        name = setName,
                        pieces = tier,
                        ts = now,
                        lv = lv,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录套装共鸣：%s (%d 件)", setName, tier)
                end
            end
        end
    end
end

function Journey:CheckFishingEquip()
    if not self:IsRecording() then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if not (GetInventoryItemLink and GetItemInfoInstant) then return end
    local ok, link = pcall(GetInventoryItemLink, "player", 16)
    link = ok and SafeStr(link) or nil
    if not link then return end
    local itemID = tonumber(link:match("|Hitem:(%d+):"))
    if not itemID then return end
    local _, _, _, _, _, classID, subClassID = GetItemInfoInstant(itemID)
    if classID ~= 2 or subClassID ~= 20 then return end
    local now = time()
    if (now - RT.lastFishingAt) < CFG.FISHING_COOLDOWN then return end
    RT.lastFishingAt = now
    local j = self:GetData()
    if not j then return end
    local z, sub = GetZoneInfo()
    j.summary.fishingTrips = (j.summary.fishingTrips or 0) + 1
    if z ~= "" then
        j.summary.fishingZones[z] = (j.summary.fishingZones[z] or 0) + 1
    end
    if not j.summary.hasFirstFishing then
        j.summary.hasFirstFishing = true
        j.summary.milestones = (j.summary.milestones or 0) + 1
        local poleName = link:match("|h%[(.-)%]|h") or ""
        PushEvent(j, {
            t = "fishing_moment",
            pole = poleName,
            ts = now,
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录暂别战火湖畔垂钓：%s (%s)", poleName, z)
    end
end

function Journey:CheckPvpKills(silentInit)
    if not self:IsRecording() or not GetPVPLifetimeStats then return end
    local ok, hk, dk = pcall(GetPVPLifetimeStats)
    hk = ok and SafeNum(hk) or nil
    dk = ok and SafeNum(dk) or nil
    if not hk then return end
    local j = self:GetData()
    if not j then return end
    local tier = 0
    for i = 1, #CFG.HK_TIERS do
        if hk >= CFG.HK_TIERS[i] then tier = CFG.HK_TIERS[i] end
    end
    if j.lastHkCount == nil or silentInit then
        j.lastHkCount = hk
        j.lastDkCount = dk or 0
        if tier > (j.summary.maxHkTier or 0) then
            j.summary.maxHkTier = tier
        end
        return
    end
    local z, sub = GetZoneInfo()
    local lv = (UnitLevel and UnitLevel("player")) or 1
    local now = time()
    if tier > (j.summary.maxHkTier or 0) then
        j.summary.maxHkTier = tier
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "milestone",
            kind = (tier == 1) and "first_hk" or "hk_milestone",
            count = tier,
            total = hk,
            ts = now,
            lv = lv,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录荣誉击杀里程碑：%d 斩", tier)
    end
    if dk and dk > (j.lastDkCount or 0) then
        j.summary.dishonorableKills = (j.summary.dishonorableKills or 0) + (dk - (j.lastDkCount or 0))
        PushEvent(j, {
            t = "dishonorable_kill",
            total = dk,
            ts = now,
            lv = lv,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录非荣誉印记（累计 %d）", dk)
    end
    j.lastHkCount = hk
    j.lastDkCount = dk or j.lastDkCount
end

function Journey:CheckFirstRaidGroup()
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j or j.summary.hasFirstRaidGroup then return end
    if not (IsInRaid and IsInRaid()) then return end
    local size = (GetNumGroupMembers and SafeNum(GetNumGroupMembers())) or 0
    if size < 6 then return end
    j.summary.hasFirstRaidGroup = true
    local z, sub = GetZoneInfo()
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "milestone",
        kind = "first_raid_group",
        size = size,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录首次踏入大团远征（%d 人团）", size)
end

function Journey:RecordRollLuck(val, src, itemName)
    if val ~= 100 and val ~= 1 then return end
    local now = time()
    if (now - RT.lastRollAt) < 3 then return end
    RT.lastRollAt = now
    local j = self:GetData()
    if not j then return end
    if val == 100 then
        j.summary.roll100 = (j.summary.roll100 or 0) + 1
    else
        j.summary.roll1 = (j.summary.roll1 or 0) + 1
    end
    local z, sub = GetZoneInfo()
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "roll_luck",
        roll = val,
        src = src or "roll",
        item = SafeStr(itemName),
        ts = now,
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录欧非骰子：%d 点（%s）", val, tostring(itemName or src or "roll"))
end

function Journey:CheckComeback()
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j or not j.lastSeenAt then return end
    local now = time()
    local diff = now - j.lastSeenAt
    if diff >= (7 * 86400) then
        local awayDays = math.floor(diff / 86400)
        local z, sub = GetZoneInfo()
        j.summary.comebacks = (j.summary.comebacks or 0) + 1
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "comeback",
            awayDays = awayDays,
            ts = now,
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录阔别重逢（阔别 %d 天）", awayDays)
    end
end

function Journey:CheckIconicLandmark()
    if not self:IsRecording() then return end
    local sub = (GetSubZoneText and SafeStr(GetSubZoneText())) or nil
    if not sub then return end
    local key = ICONIC_LANDMARKS[sub]
    if not key then return end
    local j = self:GetData()
    if not j or j.seenLandmarks[key] then return end
    j.seenLandmarks[key] = true
    local z = (GetRealZoneText and SafeStr(GetRealZoneText())) or ""
    j.summary.landmarks = (j.summary.landmarks or 0) + 1
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "landmark",
        id = key,
        name = sub,
        z = z,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
    })
    AN.Debug("冒险日志记录传奇地标打卡：%s (%s)", sub, z)
end

function Journey:CheckCompanionPets(silentInit, newPetGuid)
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j then return end
    local isFirstSnap = (j.seenCompPets == nil)
    if isFirstSnap then j.seenCompPets = {} end
    local z, sub = GetZoneInfo()
    local lv = (UnitLevel and UnitLevel("player")) or 1
    local now = time()

    if newPetGuid and C_PetJournal and C_PetJournal.GetPetInfoByPetID then
        local ok, speciesID, customName, _, _, _, _, _, speciesName = pcall(C_PetJournal.GetPetInfoByPetID, newPetGuid)
        local pName = ok and (SafeStr(customName) or SafeStr(speciesName)) or nil
        local pKey = ok and SafeNum(speciesID) or pName
        if pKey and not j.seenCompPets[pKey] then
            j.seenCompPets[pKey] = true
            if not isFirstSnap and not silentInit then
                j.summary.companionPets = (j.summary.companionPets or 0) + 1
                j.summary.milestones = (j.summary.milestones or 0) + 1
                PushEvent(j, {
                    t = "milestone",
                    kind = "companion_pet",
                    name = pName or ("Pet #" .. tostring(pKey)),
                    ts = now,
                    lv = lv,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录随行小宠物：%s", tostring(pName))
            end
        end
        return
    end

    if GetNumCompanions and GetCompanionInfo then
        local okN, num = pcall(GetNumCompanions, "CRITTER")
        num = okN and SafeNum(num) or 0
        for i = 1, num do
            local okI, cid, cName = pcall(GetCompanionInfo, "CRITTER", i)
            local pKey = (okI and SafeNum(cid)) or (okI and SafeStr(cName))
            if pKey and not j.seenCompPets[pKey] then
                j.seenCompPets[pKey] = true
                if not isFirstSnap and not silentInit then
                    local nm = SafeStr(cName) or ("Pet #" .. tostring(pKey))
                    j.summary.companionPets = (j.summary.companionPets or 0) + 1
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "milestone",
                        kind = "companion_pet",
                        name = nm,
                        ts = now,
                        lv = lv,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录随行小宠物：%s", nm)
                end
            end
        end
    end
end

function Journey:CheckFirstParty()
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j or j.summary.hasFirstParty then return end
    if not (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid()) then return end
    local size = (GetNumGroupMembers and SafeNum(GetNumGroupMembers())) or 0
    if size < 4 then return end
    j.summary.hasFirstParty = true
    local z, sub = GetZoneInfo()
    local party = SnapshotPartyNames(4)
    TouchCompanions(j, party)
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "milestone",
        kind = "first_party",
        size = size,
        party = party,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录第一支满编小队（%d 人）", size)
end

function Journey:CheckBankSlots(silentInit)
    if not self:IsRecording() or not GetNumBankSlots then return end
    local ok, numSlots = pcall(GetNumBankSlots)
    numSlots = ok and SafeNum(numSlots) or nil
    if not numSlots then return end
    local j = self:GetData()
    if not j then return end
    if j.lastBankSlots == nil or silentInit then
        j.lastBankSlots = numSlots
        return
    end
    if numSlots > j.lastBankSlots then
        j.lastBankSlots = numSlots
        local z, sub = GetZoneInfo()
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "milestone",
            kind = "bank_expand",
            slots = numSlots,
            ts = time(),
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录扩建主城银行金库（第 %d 格）", numSlots)
    end
end

function Journey:CheckZonePvpBoundary(silentInit)
    if not self:IsRecording() or not GetZonePVPInfo then return end
    if IsInInstance and IsInInstance() then return end
    local j = self:GetData()
    if not j then return end
    if j.summary.hasFirstContested and j.summary.hasFirstHostile then return end
    local ok, pvpType = pcall(GetZonePVPInfo)
    pvpType = ok and SafeStr(pvpType) or nil
    if not pvpType then return end
    local z, sub = GetZoneInfo()
    if z == "" then return end
    if pvpType == "contested" and not j.summary.hasFirstContested then
        j.summary.hasFirstContested = true
        if not silentInit then
            j.summary.milestones = (j.summary.milestones or 0) + 1
            PushEvent(j, {
                t = "milestone",
                kind = "first_contested",
                ts = time(),
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = z,
                sub = sub ~= "" and sub or nil,
            })
            AN.Debug("冒险日志记录初入争夺领土：%s", z)
        end
    elseif pvpType == "hostile" and not j.summary.hasFirstHostile then
        j.summary.hasFirstHostile = true
        if not silentInit then
            j.summary.milestones = (j.summary.milestones or 0) + 1
            PushEvent(j, {
                t = "milestone",
                kind = "first_hostile",
                ts = time(),
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = z,
                sub = sub ~= "" and sub or nil,
            })
            AN.Debug("冒险日志记录深入敌对领土：%s", z)
        end
    end
end

function Journey:CheckAnniversary()
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j or not j.authorizedAt then return end
    local days = math.floor(math.max(0, time() - j.authorizedAt) / 86400)
    local tier = 0
    for i = 1, #CFG.ANNIVERSARY_TIERS do
        if days >= CFG.ANNIVERSARY_TIERS[i] then tier = CFG.ANNIVERSARY_TIERS[i] end
    end
    if tier > (j.summary.maxAnniversaryTier or 0) then
        j.summary.maxAnniversaryTier = tier
        local z, sub = GetZoneInfo()
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "anniversary",
            days = tier,
            ts = time(),
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录启程 %d 天纪念日", tier)
    end
end

function Journey:RecordCoronation(lv)
    if not self:IsRecording() then return end
    local j = self:GetData()
    if not j then return end
    local z, sub = GetZoneInfo()
    local gear = {
        head = GetSlotItemNameSafe(1),
        shoulder = GetSlotItemNameSafe(3),
        chest = GetSlotItemNameSafe(5),
        weapon = GetSlotItemNameSafe(16),
        offhand = GetSlotItemNameSafe(17),
        trinket1 = GetSlotItemNameSafe(13),
        trinket2 = GetSlotItemNameSafe(14),
    }
    local talents = GetTalentSummarySafe()
    local gold = GetMoney and math.floor((GetMoney() or 0) / 10000) or 0
    local guild = (GetGuildInfo and SafeStr(GetGuildInfo("player"))) or nil
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "coronation",
        lv = lv or 60,
        gear = gear,
        talents = talents,
        gold = gold,
        guild = guild,
        hearth = SafeStr(j.lastBindLoc),
        party = SnapshotPartyNames(10),
        z = z,
        sub = sub ~= "" and sub or nil,
        ts = time(),
    })
    AN.Debug("冒险日志记录 60 级满级加冕全景留影：%s", z)
end

function Journey:OnStoryReplayed(nodeId, title)
    if not self:IsRecording() or not SafeStr(nodeId) then return end
    local j = self:GetData()
    if not j then return end
    j.summary.replayedStories = (j.summary.replayedStories or 0) + 1
    if j.seenReplays[nodeId] then return end
    j.seenReplays[nodeId] = true
    local z, sub = GetZoneInfo()
    PushEvent(j, {
        t = "story_replayed",
        nodeId = nodeId,
        title = SafeStr(title) or nodeId,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录驻足重听的故事：%s", tostring(title or nodeId))
end

function Journey:AddChapter(title)
    local L = AN.L or {}
    local j = self:GetData()
    if not j or not j.authorized then
        AN.Print(L.JOURNEY_NEED_AUTH or "Please authorize Adventure Journal first (/azn journey).")
        return false
    end
    local clean = (title or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[\r\n]+", " ")
    if clean == "" then
        AN.Print(L.JOURNEY_CHAPTER_USAGE or "Usage: /azn chapter <chapter title>")
        return false
    end
    if #clean > 120 then clean = clean:sub(1, 120) end
    local z, sub = GetZoneInfo()
    j.summary.chapters = (j.summary.chapters or 0) + 1
    PushEvent(j, {
        t = "chapter",
        title = clean,
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Print(L.JOURNEY_CHAPTER_OK or "Saved chapter bookmark #%d: %s", j.summary.chapters, clean)
    self:RefreshWindow()
    return true
end

function Journey:SetBookTagline(text)
    local L = AN.L or {}
    local j = self:GetData()
    if not j or not j.authorized then
        AN.Print(L.JOURNEY_NEED_AUTH or "Please authorize Adventure Journal first (/azn journey).")
        return false
    end
    local clean = (text or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[\r\n]+", " ")
    if #clean > 160 then clean = clean:sub(1, 160) end
    j.bookTagline = clean
    AN.Print(L.JOURNEY_TAGLINE_OK or "Updated Adventure Book persona/subtitle: %s", clean ~= "" and clean or (L.NONE or "none"))
    self:RefreshWindow()
    return true
end

function Journey:RecordRareKill(name, classification)
    local j = self:GetData()
    if not j or not SafeStr(name) then return end
    local z, sub = GetZoneInfo()
    j.summary.rareKills = (j.summary.rareKills or 0) + 1
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "rare_kill",
        name = name,
        tier = classification or "rare",
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
        party = SnapshotPartyNames(4),
    })
    AN.Debug("冒险日志记录稀有/世界首领手刃：%s (%s)", name, tostring(classification))
end

local function ResolveDeathKillerSafe()
    -- 1. Try Blizzard's post-death C_DeathRecap if available and non-secret
    if C_DeathRecap and C_DeathRecap.GetRecapEvents then
        local ok, events = pcall(C_DeathRecap.GetRecapEvents)
        if ok and type(events) == "table" and #events > 0 then
            for i = #events, 1, -1 do
                local ev = events[i]
                if type(ev) == "table" then
                    local src = SafeStr(ev.sourceName)
                    if src then
                        return src, false
                    end
                end
            end
        end
    end
    -- 2. Fallback to current hostile target or recently engaged hostile target (guarded against secret values)
    if UnitExists and UnitExists("target") and UnitCanAttack and UnitCanAttack("player", "target") then
        local okN, tName = pcall(UnitName, "target")
        local name = okN and SafeStr(tName) or nil
        if name then
            local okP, isP = pcall(UnitIsPlayer, "target")
            return name, (okP and IsSafeVal(isP) and isP) and true or false
        end
    end
    if RT.lastHostileTarget and (GetTime() - RT.lastHostileAt) <= 30 then
        return RT.lastHostileTarget, RT.lastHostileIsPlayer
    end
    return nil, false
end

function Journey:CheckClassMilestones(silentInit)
    RT.spellCheckPending = false
    if not self:IsRecording() then return end
    local cls = RT.playerClassEn or (UnitClass and select(2, UnitClass("player")))
    local list = cls and CLASS_SOUL_SPELLS[cls]
    if not list then return end
    local knowFn = IsPlayerSpell or IsSpellKnown
    if not knowFn then return end

    local j = self:GetData()
    local isFirstSnap = (j.seenSpells == nil)
    if isFirstSnap then j.seenSpells = {} end
    local z, sub = GetZoneInfo()
    local lv = (UnitLevel and UnitLevel("player")) or 1

    for i = 1, #list do
        local sid = list[i]
        if not j.seenSpells[sid] and knowFn(sid) then
            j.seenSpells[sid] = true
            if not isFirstSnap and not silentInit then
                local sName = GetSpellNameSafe(sid)
                j.summary.milestones = (j.summary.milestones or 0) + 1
                PushEvent(j, {
                    t = "class_milestone",
                    spellId = sid,
                    name = sName,
                    ts = time(),
                    lv = lv,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录职业灵魂时刻：%s (#%d)", sName, sid)
            end
        end
    end

    -- Classic profession specializations (Gnomish/Goblin Eng, Sword/Hammer/Axe/Armor Smith, Leatherworking specs)
    for i = 1, #PROF_SPEC_SPELLS do
        local sid = PROF_SPEC_SPELLS[i]
        local skey = "spec_" .. tostring(sid)
        if not j.seenSpells[skey] and knowFn(sid) then
            j.seenSpells[skey] = true
            if not isFirstSnap and not silentInit then
                local sName = GetSpellNameSafe(sid)
                j.summary.milestones = (j.summary.milestones or 0) + 1
                PushEvent(j, {
                    t = "prof_spec",
                    spellId = sid,
                    name = sName,
                    ts = time(),
                    lv = lv,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录工匠专精分支：%s (#%d)", sName, sid)
            end
        end
    end
end

function Journey:CheckPvpRank(silentInit)
    if not self:IsRecording() or not UnitPVPRank then return end
    local j = self:GetData()
    local rankId = UnitPVPRank("player") or 0
    local rankName, rankNum = "", 0
    if rankId > 0 and GetPVPRankInfo then
        rankName, rankNum = GetPVPRankInfo(rankId, "player")
        rankNum = rankNum or 0
    end
    if j.lastPvpRank == nil then
        j.lastPvpRank = rankNum
        if silentInit then return end
    end
    if rankNum > (j.lastPvpRank or 0) then
        j.lastPvpRank = rankNum
        local z, sub = GetZoneInfo()
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "pvp_rank",
            rank = rankNum,
            title = rankName or "",
            ts = time(),
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        AN.Debug("冒险日志记录军衔晋升：R%d %s", rankNum, rankName or "")
    end
end

function Journey:CheckHunterPet()
    if not self:IsRecording() or RT.playerClassEn ~= "HUNTER" then return end
    if not UnitExists or not UnitExists("pet") then return end
    local petName = UnitName and UnitName("pet")
    local family = UnitCreatureFamily and UnitCreatureFamily("pet")
    if not petName or petName == "" or petName == UNKNOWNOBJECT then return end
    if family and petName == family then return end -- only record when player actually gave pet a custom name!
    local j = self:GetData()
    if not j or j.seenPets[petName] then return end
    j.seenPets[petName] = true
    local z, sub = GetZoneInfo()
    j.summary.milestones = (j.summary.milestones or 0) + 1
    PushEvent(j, {
        t = "milestone",
        kind = "pet_named",
        name = petName,
        family = family or "",
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
    })
    AN.Debug("冒险日志记录战宠命名：%s（%s）", petName, family or "")
end

------------------------------------------------------------------------
-- Event Registration (Strictly Opt-In, 100% 12.0 Midnight / 1.60.1 Compliant, ZERO CLEU)
------------------------------------------------------------------------
function Journey:SyncEventRegistration()
    jf:UnregisterAllEvents()
    if not self:IsRecording() then
        RT.lastHostileTarget, RT.lastHostileIsPlayer, RT.lastHostileAt = nil, false, 0
        RT.trackedRareName, RT.trackedRareClass, RT.trackedRareAt = nil, nil, 0
        RT.bagCheckPending, RT.talentCheckPending, RT.auraCheckPending = false, false, false
        RT.tradeBothAccepted, RT.tradePartner, RT.inActiveBgName, RT.bgOutcomeLogged = false, nil, nil, false
        RT.lastDiedAt, RT.releasedSpiritSinceDeath = 0, false
        return
    end
    RT.playerClassEn = UnitClass and select(2, UnitClass("player")) or nil
    InitSelfLootPrefixes()
    InitSelfCraftPrefixes()
    InitSystemPatterns()
    for _, ev in ipairs({
        "PLAYER_ENTERING_WORLD",
        "ZONE_CHANGED_NEW_AREA",
        "ZONE_CHANGED",
        "ZONE_CHANGED_INDOORS",
        "PLAYER_UPDATE_RESTING",
        "PLAYER_LEVEL_UP",
        "QUEST_TURNED_IN",
        "PLAYER_DEAD",
        "PLAYER_UNGHOST",
        "PLAYER_ALIVE",
        "ENCOUNTER_END",
        "BOSS_KILL",
        "CHAT_MSG_LOOT",
        "CHAT_MSG_SYSTEM",
        "HEARTHSTONE_BOUND",
        "GOSSIP_CLOSED",
        "RESURRECT_REQUEST",
        "CONFIRM_SUMMON",
        "MIRROR_TIMER_START",
        "SCREENSHOT_SUCCEEDED",
        "UPDATE_BATTLEFIELD_SCORE",
        "BANKFRAME_OPENED",
        "PLAYERBANKBAGSLOTS_CHANGED",
        "MAIL_SEND_SUCCESS",
        "READY_CHECK",
        "TIME_PLAYED_MSG",
        "PLAYER_MONEY",
        "PLAYER_GUILD_UPDATE",
        "SKILL_LINES_CHANGED",
        "LEARNED_SPELL_IN_TAB",
        "PLAYER_EQUIPMENT_CHANGED",
        "PLAYER_PVP_RANK_CHANGED",
        "PLAYER_PVP_KILLS_CHANGED",
        "PLAYER_TARGET_CHANGED",
        "PLAYER_CONTROL_LOST",
        "PLAYER_CONTROL_GAINED",
        "PLAYER_REGEN_ENABLED",
        "ITEM_TEXT_READY",
        "BAG_UPDATE_DELAYED",
        "PLAYER_TALENT_UPDATE",
        "CHARACTER_POINTS_CHANGED",
        "TRADE_SHOW",
        "TRADE_ACCEPT_UPDATE",
        "TRADE_CLOSED",
        "PLAYER_LOGOUT",
        "NEW_MOUNT_ADDED",
        "NEW_PET_ADDED",
        "COMPANION_LEARNED",
    }) do
        pcall(jf.RegisterEvent, jf, ev)
    end
    -- OOC-only debounced player aura listener for Classic world buffs & fun elixirs
    if jf.RegisterUnitEvent then
        pcall(jf.RegisterUnitEvent, jf, "UNIT_AURA", "player")
    end
    -- Hunter-only pet naming tracker (zero overhead for all other classes)
    if RT.playerClassEn == "HUNTER" and jf.RegisterUnitEvent then
        pcall(jf.RegisterUnitEvent, jf, "UNIT_PET", "player")
    end
end

jf:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_TARGET_CHANGED" then
        -- Safe read-only target snapshot (fully guarded against 12.0 secret values)
        if UnitExists and UnitExists("target") and UnitCanAttack and UnitCanAttack("player", "target") then
            local okN, tName = pcall(UnitName, "target")
            local name = okN and SafeStr(tName) or nil
            if name then
                local okP, isP = pcall(UnitIsPlayer, "target")
                RT.lastHostileTarget = name
                RT.lastHostileIsPlayer = (okP and IsSafeVal(isP) and isP) and true or false
                RT.lastHostileAt = GetTime()
                if UnitClassification then
                    local okC, cls = pcall(UnitClassification, "target")
                    cls = okC and SafeStr(cls) or nil
                    if cls == "rare" or cls == "rareelite" or cls == "worldboss" then
                        RT.trackedRareName = name
                        RT.trackedRareClass = cls
                        RT.trackedRareAt = GetTime()
                    end
                end
            end
        end
        return
    end

    if event == "PLAYER_REGEN_ENABLED" then
        -- Defer 0.2s cleanly out of combat lockdown so all unit stats are guaranteed non-secret
        C_Timer.After(0.2, function()
            if not Journey:IsRecording() then return end
            if InCombatLockdown and InCombatLockdown() then return end
            if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end

            local now = time()
            -- 0. Rare / World Boss kill & Nemesis Revenge detection (target dead right after combat, zero CLEU!)
            if UnitExists and UnitExists("target") and UnitIsDead then
                local okD, isDead = pcall(UnitIsDead, "target")
                local okN, tName = pcall(UnitName, "target")
                tName = okN and SafeStr(tName) or nil
                if okD and IsSafeVal(isDead) and isDead and tName then
                    if RT.trackedRareName and tName == RT.trackedRareName and (GetTime() - RT.trackedRareAt) <= 300 then
                        Journey:RecordRareKill(RT.trackedRareName, RT.trackedRareClass)
                        RT.trackedRareName, RT.trackedRareClass, RT.trackedRareAt = nil, nil, 0
                    end
                    local jRev = Journey:GetData()
                    if jRev and jRev.summary.nemesis[tName] and jRev.summary.nemesis[tName] >= 1 and not jRev.seenRevenges[tName] then
                        jRev.seenRevenges[tName] = true
                        local z, sub = GetZoneInfo()
                        jRev.summary.revenges = (jRev.summary.revenges or 0) + 1
                        jRev.summary.milestones = (jRev.summary.milestones or 0) + 1
                        PushEvent(jRev, {
                            t = "nemesis_revenge",
                            name = tName,
                            deathsBefore = jRev.summary.nemesis[tName],
                            ts = now,
                            lv = (UnitLevel and UnitLevel("player")) or 1,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                            party = SnapshotPartyNames(4),
                        })
                        AN.Debug("冒险日志记录宿敌复仇成功：%s（此前阵亡 %d 次）", tName, jRev.summary.nemesis[tName])
                    end
                    -- Solo Giant Slayer detection (killed a mob >= 5 levels above player solo!)
                    if jRev and not (IsInGroup and IsInGroup()) then
                        local okP, isP = pcall(UnitIsPlayer or function() return false end, "target")
                        local okL, tLv = pcall(UnitLevel or function() return 0 end, "target")
                        tLv = okL and SafeNum(tLv) or 0
                        local myLv = (UnitLevel and SafeNum(UnitLevel("player"))) or 1
                        if (not (okP and IsSafeVal(isP) and isP)) and tLv > 0 and tLv >= (myLv + 5) then
                            local diff = tLv - myLv
                            local isRecord = diff > (jRev.summary.maxOverlevelKill or 0)
                            if (not jRev.summary.hasGiantSlayer) or (isRecord and (now - RT.lastGiantSlayerAt) >= 3600) then
                                jRev.summary.hasGiantSlayer = true
                                if isRecord then jRev.summary.maxOverlevelKill = diff end
                                RT.lastGiantSlayerAt = now
                                local z, sub = GetZoneInfo()
                                jRev.summary.milestones = (jRev.summary.milestones or 0) + 1
                                PushEvent(jRev, {
                                    t = "giant_slayer",
                                    name = tName,
                                    targetLv = tLv,
                                    lv = myLv,
                                    ts = now,
                                    z = z,
                                    sub = sub ~= "" and sub or nil,
                                })
                                AN.Debug("冒险日志记录孤胆越级斩杀：%s (Lv%d vs Lv%d)", tName, tLv, myLv)
                            end
                        end
                    end
                end
            end
            Journey:CheckFirstParty()
            Journey:CheckFirstRaidGroup()

            local okH, hp = pcall(UnitHealth, "player")
            local okM, maxHp = pcall(UnitHealthMax, "player")
            hp, maxHp = okH and SafeNum(hp) or nil, okM and SafeNum(maxHp) or nil
            local hpPct = (hp and maxHp and maxHp > 0) and (hp / maxHp) or 1

            -- 1. Zero-overhead "Last Standing" check (all party allies dead, only you survived!)
            if IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid()) and (now - RT.lastStandingAt) >= CFG.CLOSE_CALL_COOLDOWN then
                local present, dead = 0, 0
                for i = 1, 4 do
                    local u = "party" .. i
                    if UnitExists and UnitExists(u) then
                        present = present + 1
                        local okU, uDead = pcall(UnitIsDeadOrGhost, u)
                        if okU and IsSafeVal(uDead) and uDead then
                            dead = dead + 1
                        end
                    end
                end
                if present >= 1 and dead == present then
                    RT.lastStandingAt = now
                    local j = Journey:GetData()
                    if j then
                        local z, sub = GetZoneInfo()
                        j.summary.lastStandings = (j.summary.lastStandings or 0) + 1
                        PushEvent(j, {
                            t = "last_standing",
                            ts = now,
                            lv = (UnitLevel and UnitLevel("player")) or 1,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                            hp = math.max(1, math.floor(hpPct * 100 + 0.5)),
                            allies = present,
                            party = SnapshotPartyNames(4),
                        })
                        AN.Debug("冒险日志记录团灭孤胆幸存者（%d 位队友倒地）", present)
                    end
                end
            end

            -- 2. Zero-overhead "close call" check right after combat ends (survived with <= 8% HP!)
            if hp and maxHp and maxHp > 0 and hp > 0 and hpPct <= 0.08 then
                if (now - RT.lastCloseCallAt) >= CFG.CLOSE_CALL_COOLDOWN then
                    RT.lastCloseCallAt = now
                    local j = Journey:GetData()
                    if j then
                        local z, sub = GetZoneInfo()
                        local recentK = (RT.lastHostileTarget and (GetTime() - RT.lastHostileAt) <= 30) and RT.lastHostileTarget or nil
                        local recentPvp = recentK and RT.lastHostileIsPlayer or nil
                        j.summary.closeCalls = (j.summary.closeCalls or 0) + 1
                        PushEvent(j, {
                            t = "close_call",
                            ts = now,
                            lv = (UnitLevel and UnitLevel("player")) or 1,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                            hp = math.max(1, math.floor(hpPct * 100 + 0.5)),
                            k = recentK,
                            pvp = recentPvp,
                        })
                        AN.Debug("冒险日志记录九死一生（残血 %d%%）", math.max(1, math.floor(hpPct * 100 + 0.5)))
                    end
                end
            end
        end)
        return
    end

    -- FAST PATH: Low-frequency system messages (Discovery / Auction / Drunk / Reputation / Duels)
    if event == "CHAT_MSG_SYSTEM" then
        local msg = ...
        if not SafeStr(msg) then return end
        if not PAT.duelPatterns then InitSystemPatterns() end

        -- 0a. Zone/subzone exploration counter (zero event bloat!)
        if PAT.DISCOVER_PREFIX and msg:sub(1, #PAT.DISCOVER_PREFIX) == PAT.DISCOVER_PREFIX then
            local j = Journey:GetData()
            if j then j.summary.discovered = (j.summary.discovered or 0) + 1 end
            return
        end

        -- 0a2. New flight path unlocked (ERR_NEWTAXIPATH exact match)
        if PAT.NEW_TAXI_MSG and msg == PAT.NEW_TAXI_MSG then
            local j = Journey:GetData()
            if j then
                local z, sub = GetZoneInfo()
                j.summary.taxiNodes = (j.summary.taxiNodes or 0) + 1
                if z ~= "" and not j.seenTaxiZones[z] then
                    j.seenTaxiZones[z] = true
                    j.summary.unlockedFlightZones[#j.summary.unlockedFlightZones + 1] = z
                end
                if not j.summary.hasFirstTaxiUnlock then
                    j.summary.hasFirstTaxiUnlock = true
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "milestone",
                        kind = "first_taxi_unlock",
                        ts = time(),
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录首次点亮飞行航线：%s", z)
                end
            end
            return
        end

        -- 0b. Auction house sale counter + first auction sale milestone
        if PAT.AUCTION_SOLD_PAT then
            local soldItem = msg:match(PAT.AUCTION_SOLD_PAT)
            if soldItem then
                local j = Journey:GetData()
                if j then
                    j.summary.auctionSales = (j.summary.auctionSales or 0) + 1
                    if j.summary.auctionSales == 1 and not j.summary.hasFirstAuctionSale then
                        j.summary.hasFirstAuctionSale = true
                        local z, sub = GetZoneInfo()
                        j.summary.milestones = (j.summary.milestones or 0) + 1
                        PushEvent(j, {
                            t = "milestone",
                            kind = "first_auction_sale",
                            name = SafeStr(soldItem) or "",
                            ts = time(),
                            lv = (UnitLevel and UnitLevel("player")) or 1,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                        })
                        AN.Debug("冒险日志记录人生第一笔拍卖成交：%s", tostring(soldItem))
                    end
                end
                return
            end
        end

        -- 0b2. Auction house win counter + first auction purchase milestone
        if PAT.AUCTION_WON_PAT then
            local wonItem = msg:match(PAT.AUCTION_WON_PAT)
            if wonItem then
                local j = Journey:GetData()
                if j then
                    j.summary.auctionBuys = (j.summary.auctionBuys or 0) + 1
                    if j.summary.auctionBuys == 1 and not j.summary.hasFirstAuctionWin then
                        j.summary.hasFirstAuctionWin = true
                        local z, sub = GetZoneInfo()
                        j.summary.milestones = (j.summary.milestones or 0) + 1
                        PushEvent(j, {
                            t = "milestone",
                            kind = "first_auction_win",
                            name = SafeStr(wonItem) or "",
                            ts = time(),
                            lv = (UnitLevel and UnitLevel("player")) or 1,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                        })
                        AN.Debug("冒险日志记录人生第一件拍卖拍品：%s", tostring(wonItem))
                    end
                end
                return
            end
        end

        -- 0b3. Learned crafting recipe / schematic / formula collector
        if PAT.LEARN_RECIPE_PAT then
            local recName = msg:match(PAT.LEARN_RECIPE_PAT)
            if recName then
                local j = Journey:GetData()
                if j then
                    j.summary.recipesLearned = (j.summary.recipesLearned or 0) + 1
                    local cnt = j.summary.recipesLearned
                    local z, sub = GetZoneInfo()
                    local lv = (UnitLevel and UnitLevel("player")) or 1
                    if not j.summary.hasFirstRecipe then
                        j.summary.hasFirstRecipe = true
                        j.summary.milestones = (j.summary.milestones or 0) + 1
                        PushEvent(j, {
                            t = "milestone",
                            kind = "first_recipe",
                            name = SafeStr(recName) or "",
                            ts = time(),
                            lv = lv,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                        })
                        AN.Debug("冒险日志记录工匠第一份配方：%s", tostring(recName))
                    else
                        for ri = 1, #CFG.RECIPE_TIERS do
                            local tier = CFG.RECIPE_TIERS[ri]
                            if cnt >= tier and tier > (j.summary.maxRecipeTier or 0) then
                                j.summary.maxRecipeTier = tier
                                j.summary.milestones = (j.summary.milestones or 0) + 1
                                PushEvent(j, {
                                    t = "milestone",
                                    kind = "recipe_collector",
                                    count = tier,
                                    last = SafeStr(recName) or "",
                                    ts = time(),
                                    lv = lv,
                                    z = z,
                                    sub = sub ~= "" and sub or nil,
                                })
                                AN.Debug("冒险日志记录配方收藏家：%d 份", tier)
                                break
                            end
                        end
                    end
                end
                return
            end
        end

        -- 0c. Tavern drunk night easter egg (24h cooldown)
        if PAT.DRUNK_PATTERNS then
            for i = 1, #PAT.DRUNK_PATTERNS do
                if msg:match(PAT.DRUNK_PATTERNS[i]) then
                    local now = time()
                    if (now - RT.lastDrunkAt) >= CFG.DRUNK_COOLDOWN then
                        RT.lastDrunkAt = now
                        local j = Journey:GetData()
                        if j then
                            local z, sub = GetZoneInfo()
                            j.summary.milestones = (j.summary.milestones or 0) + 1
                            PushEvent(j, {
                                t = "tavern_drunk",
                                ts = now,
                                lv = (UnitLevel and UnitLevel("player")) or 1,
                                z = z,
                                sub = sub ~= "" and sub or nil,
                            })
                            AN.Debug("冒险日志记录旅店微醺之夜：%s", z)
                        end
                    end
                    return
                end
            end
        end

        -- 1. Reputation Revered / Exalted / Hated check (1-instruction plain substring prefilter)
        local hitRev = PAT.REVERED_LABEL and msg:find(PAT.REVERED_LABEL, 1, true)
        local hitExa = PAT.EXALTED_LABEL and msg:find(PAT.EXALTED_LABEL, 1, true)
        local hitHate = PAT.HATED_LABEL and msg:find(PAT.HATED_LABEL, 1, true)
        if (hitRev or hitExa or hitHate) and PAT.repPattern and PAT.repPattern.pat then
            local a, b = msg:match(PAT.repPattern.pat)
            if a and b then
                local fac = PAT.repPattern.factionFirst and a or b
                local standing = PAT.repPattern.factionFirst and b or a
                local tier = hitExa and "exalted" or (hitRev and "revered" or "hated")
                local key = fac .. ":" .. tier
                local j = Journey:GetData()
                if j and fac ~= "" and not j.seenReps[key] then
                    j.seenReps[key] = true
                    local z, sub = GetZoneInfo()
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "reputation",
                        faction = fac,
                        standing = standing,
                        tier = tier,
                        ts = time(),
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录声望里程碑：%s -> %s", fac, standing)
                end
            end
            return
        end

        -- 2. Player-involved roll (100 / 1) & Duel result check
        local myName = UnitName and UnitName("player")
        if myName and msg:find(myName, 1, true) then
            if PAT.ROLL_SYSTEM_PAT then
                local who, rVal, rLo, rHi = msg:match(PAT.ROLL_SYSTEM_PAT)
                if who == myName then
                    local rv, lo, hi = tonumber(rVal), tonumber(rLo), tonumber(rHi)
                    if lo == 1 and hi == 100 and (rv == 100 or rv == 1) then
                        Journey:RecordRollLuck(rv, "roll", nil)
                        return
                    end
                end
            end
            for i = 1, #PAT.duelPatterns do
                local w, l = msg:match(PAT.duelPatterns[i].pat)
                if w and l then
                    local res, opp
                    if PAT.duelPatterns[i].kind == "retreat" then
                        -- Retreat template: "%1$s has fled from %2$s in a duel" (a fled from b)
                        if w == myName then res, opp = "loss", l
                        elseif l == myName then res, opp = "win", w end
                    else
                        if w == myName then res, opp = "win", l
                        elseif l == myName then res, opp = "loss", w end
                    end
                    if res and opp and opp ~= "" then
                        local j = Journey:GetData()
                        if j then
                            if res == "win" then
                                j.summary.duelWins = (j.summary.duelWins or 0) + 1
                            else
                                j.summary.duelLosses = (j.summary.duelLosses or 0) + 1
                            end
                            local z, sub = GetZoneInfo()
                            PushEvent(j, {
                                t = "duel",
                                result = res,
                                vs = opp,
                                ts = time(),
                                lv = (UnitLevel and UnitLevel("player")) or 1,
                                z = z,
                                sub = sub ~= "" and sub or nil,
                            })
                            AN.Debug("冒险日志记录插旗切磋：%s vs %s", res, opp)
                        end
                    end
                    return
                end
            end
        end
        return
    end

    -- FAST PATH: Loot, Craft & Need/Greed Roll filter (rejects >98% of loot messages via plain C-level checks)
    if event == "CHAT_MSG_LOOT" then
        local msg = ...
        if not SafeStr(msg) then return end
        -- Need/Greed 100 or 1 roll check (runs only if player's own character name appears in message)
        local myName = UnitName and UnitName("player")
        if myName and PAT.LOOT_ROLL_PATTERNS and msg:find(myName, 1, true) then
            for i = 1, #PAT.LOOT_ROLL_PATTERNS do
                local rp = PAT.LOOT_ROLL_PATTERNS[i]
                local c1, c2, c3 = msg:match(rp.pat)
                if c1 and c2 and c3 then
                    local caps = { c1, c2, c3 }
                    if caps[rp.whoIdx] == myName then
                        local rv = tonumber(caps[rp.valIdx])
                        if rv == 100 or rv == 1 then
                            local linkStr = rp.itemIdx and caps[rp.itemIdx] or ""
                            local itName = linkStr:match("|h%[(.-)%]|h") or linkStr
                            Journey:RecordRollLuck(rv, rp.src, itName)
                        end
                    end
                    return
                end
            end
        end
        local isEpic = msg:find("|cffa335ee", 1, true) ~= nil
        local isLeg = msg:find("|cffff8000", 1, true) ~= nil
        local isRare = msg:find("|cff0070dd", 1, true) ~= nil
        local j = Journey:GetData()
        if not j then return end

        local isCraft = false
        if not isEpic and not isLeg and not isRare then
            -- After first craft is recorded, white/green loot exits immediately with 1 boolean check!
            if j.summary.hasFirstCraft then return end
            if not IsSelfCraftMessage(msg) then return end
            isCraft = true
        else
            if not IsSelfLootMessage(msg) then return end
            isCraft = IsSelfCraftMessage(msg)
        end

        local itemID = tonumber(msg:match("|Hitem:(%d+):"))
        if not itemID then return end
        local itemName = msg:match("|h%[(.-)%]|h") or ("item:" .. tostring(itemID))

        -- First-ever crafted item (white/green)
        if isCraft and not isEpic and not isLeg and not isRare then
            j.summary.hasFirstCraft = true
            local z, sub = GetZoneInfo()
            j.summary.milestones = (j.summary.milestones or 0) + 1
            PushEvent(j, {
                t = "milestone",
                kind = "first_craft",
                ts = time(),
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = z,
                sub = sub ~= "" and sub or nil,
                id = itemID,
                name = itemName,
                q = msg:find("|cff1eff00", 1, true) and 2 or 1,
            })
            AN.Debug("冒险日志记录工匠初次造物：%s", itemName)
            return
        end

        local classID, subClassID
        if GetItemInfoInstant then
            _, _, _, _, _, classID, subClassID = GetItemInfoInstant(itemID)
        end
        local isMount = (classID == 15 and subClassID == 5)
        local craftKey = "craft_" .. tostring(itemID)

        if isCraft and not isMount and not isLeg then
            if j.seenItems[craftKey] then return end
            if not j.summary.hasFirstCraft then j.summary.hasFirstCraft = true end
            if isEpic and not j.summary.hasFirstEpic then j.summary.hasFirstEpic = true end
            if isRare and classID == 2 and not j.summary.hasFirstRareWeapon then j.summary.hasFirstRareWeapon = true end
            j.seenItems[craftKey] = true
            j.seenItems[itemID] = true
            local kind = isEpic and "crafted_epic" or "crafted_rare"
            local z, sub = GetZoneInfo()
            j.summary.milestones = (j.summary.milestones or 0) + 1
            PushEvent(j, {
                t = "milestone",
                kind = kind,
                ts = time(),
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = z,
                sub = sub ~= "" and sub or nil,
                id = itemID,
                name = itemName,
                q = isEpic and 4 or 3,
            })
            AN.Debug("冒险日志记录工匠杰作 [%s]：%s", kind, itemName)
            return
        end

        if j.seenItems[itemID] then return end
        local isCompPet = (classID == 15 and subClassID == 2)
        local isFirstRareWeapon = (isRare and not isMount and not isCompPet and classID == 2 and not j.summary.hasFirstRareWeapon)
        if not isMount and not isCompPet and not isEpic and not isLeg and not isFirstRareWeapon then return end

        local z, sub = GetZoneInfo()
        local kind
        if isMount then
            kind = "mount"
        elseif isCompPet then
            j.summary.companionPets = (j.summary.companionPets or 0) + 1
            kind = "companion_pet"
        elseif isFirstRareWeapon then
            j.summary.hasFirstRareWeapon = true
            kind = "first_rare_weapon"
        elseif isLeg then
            if isCraft and not j.summary.hasFirstCraft then j.summary.hasFirstCraft = true end
            kind = "legendary"
        elseif not j.summary.hasFirstEpic then
            j.summary.hasFirstEpic = true
            kind = "first_epic"
        else
            kind = "epic"
        end
        j.seenItems[itemID] = true
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "milestone",
            kind = kind,
            ts = time(),
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
            id = itemID,
            name = itemName,
            q = isLeg and 5 or (isEpic and 4 or 3),
        })
        AN.Debug("冒险日志记录珍稀里程碑 [%s]：%s", kind, itemName)
        return
    end

    if event == "NEW_MOUNT_ADDED" then
        local mountID = ...
        if not mountID then return end
        local j = Journey:GetData()
        local key = "mount_" .. tostring(mountID)
        if not j or j.seenItems[key] then return end
        local mName = (C_MountJournal and C_MountJournal.GetMountInfoByID and C_MountJournal.GetMountInfoByID(mountID)) or ("Mount #" .. tostring(mountID))
        local z, sub = GetZoneInfo()
        j.seenItems[key] = true
        j.summary.milestones = (j.summary.milestones or 0) + 1
        PushEvent(j, {
            t = "milestone",
            kind = "mount",
            ts = time(),
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
            id = mountID,
            name = mName,
            q = 4,
        })
        return
    end

    if event == "QUEST_TURNED_IN" then
        local questID = ...
        if not questID then return end
        local j = Journey:GetData()
        if not j then return end
        local z, sub = GetZoneInfo()
        local party = SnapshotPartyNames(4)
        j.summary.quests = (j.summary.quests or 0) + 1
        if party then
            j.summary.groupQuests = (j.summary.groupQuests or 0) + 1
        end
        TouchCompanions(j, party)
        PushEvent(j, {
            t = "quest_done",
            ts = time(),
            lv = (UnitLevel and UnitLevel("player")) or 1,
            qid = questID,
            z = z,
            sub = sub ~= "" and sub or nil,
            party = party,
        })
        Journey:CheckFirstParty()
        Journey:CheckFirstRaidGroup()
    elseif event == "PLAYER_LEVEL_UP" then
        local newLevel = ...
        local j = Journey:GetData()
        if not j then return end
        local now = time()
        local lv = tonumber(newLevel) or ((UnitLevel and UnitLevel("player")) or 1)
        if j.profile then j.profile.currentLevel = lv end
        local elapsed = j.lastLevelUpAt and math.max(0, now - j.lastLevelUpAt) or nil
        j.lastLevelUpAt = now
        local z, sub = GetZoneInfo()
        PushEvent(j, {
            t = "level",
            ts = now,
            lv = lv,
            elapsed = elapsed,
            z = z,
            sub = sub ~= "" and sub or nil,
        })
        -- Deathless leveling streak tracker (10 / 20 / 30 / 40 / 50 levels without dying!)
        if j.deathlessStartLv == nil then
            j.deathlessStartLv = math.max(1, lv - 1)
        end
        local streak = lv - j.deathlessStartLv
        if streak > (j.summary.bestDeathlessLevels or 0) then
            j.summary.bestDeathlessLevels = streak
        end
        for di = 1, #CFG.DEATHLESS_TIERS do
            local tier = CFG.DEATHLESS_TIERS[di]
            if streak >= tier and tier > (j.summary.maxDeathlessTier or 0) then
                j.summary.maxDeathlessTier = tier
                j.summary.milestones = (j.summary.milestones or 0) + 1
                PushEvent(j, {
                    t = "milestone",
                    kind = "deathless_streak",
                    levels = tier,
                    fromLv = j.deathlessStartLv,
                    toLv = lv,
                    ts = now,
                    lv = lv,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录不死金身连升 %d 级（Lv%d -> Lv%d）", tier, j.deathlessStartLv, lv)
                break
            end
        end
        if lv > 0 and (lv % 10 == 0) then
            C_Timer.After(1.0, function() Journey:RecordDecadeSnapshot(lv) end)
        end
        if lv == 60 and not j.summary.hasCoronation then
            j.summary.hasCoronation = true
            C_Timer.After(1.2, function() Journey:RecordCoronation(60) end)
        end
    elseif event == "PLAYER_DEAD" then
        local j = Journey:GetData()
        if not j then return end
        local now = time()
        RT.lastDiedAt = now
        RT.releasedSpiritSinceDeath = false
        j.deathlessStartLv = (UnitLevel and UnitLevel("player")) or 1
        local z, sub = GetZoneInfo()
        local killer, isPvp = ResolveDeathKillerSafe()
        isPvp = (killer ~= nil and isPvp) and true or nil
        RT.lastHostileTarget, RT.lastHostileIsPlayer, RT.lastHostileAt = nil, false, 0

        -- Fun environmental cause detection (100% safe non-secret state checks: elevators / drowning!)
        local cause = nil
        local okF, isFall = pcall(IsFalling or function() return false end)
        local okS, isSwim = pcall(IsSwimming or function() return false end)
        if okF and IsSafeVal(isFall) and isFall then
            cause = "fall"
            j.summary.fallDeaths = (j.summary.fallDeaths or 0) + 1
        elseif okS and IsSafeVal(isSwim) and isSwim then
            cause = "swim"
            j.summary.swimDeaths = (j.summary.swimDeaths or 0) + 1
        end

        j.summary.deaths = (j.summary.deaths or 0) + 1
        if killer then
            if isPvp then
                j.summary.pvpNemesis[killer] = (j.summary.pvpNemesis[killer] or 0) + 1
            else
                j.summary.nemesis[killer] = (j.summary.nemesis[killer] or 0) + 1
            end
        end
        if Journey.activeDungeon then
            Journey.activeDungeon.deaths = (Journey.activeDungeon.deaths or 0) + 1
        end

        -- Merge consecutive wipes to the same killer in the same zone within 15 minutes
        local prev = j.events[#j.events]
        if prev and prev.t == "death" and prev.z == z and prev.k == killer and prev.pvp == isPvp and prev.cause == cause and (now - (prev.ts or 0)) <= CFG.DEATH_MERGE_WINDOW then
            prev.cnt = (prev.cnt or 1) + 1
            prev.ts = now
        else
            PushEvent(j, {
                t = "death",
                ts = now,
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = z,
                sub = sub ~= "" and sub or nil,
                k = killer,
                pvp = isPvp,
                cause = cause,
                cnt = 1,
            })
        end
        -- Check if any equipped gear broke to 0 durability (zero new events, 24h cooldown)
        if GetInventoryItemDurability and (now - RT.lastGearBrokenAt) >= CFG.BROKE_COOLDOWN then
            for i = 1, #CFG.DURABILITY_SLOTS do
                local slot = CFG.DURABILITY_SLOTS[i]
                local okD, cur, mx = pcall(GetInventoryItemDurability, slot)
                if okD and SafeNum(cur) == 0 and SafeNum(mx) and mx > 0 then
                    RT.lastGearBrokenAt = now
                    j.summary.gearBroken = (j.summary.gearBroken or 0) + 1
                    PushEvent(j, {
                        t = "gear_broken",
                        item = GetSlotItemNameSafe(slot),
                        ts = now,
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录铠甲崩裂破甲时刻：%s", z)
                    break
                end
            end
        end
    elseif event == "RESURRECT_REQUEST" then
        local caster = ...
        caster = SafeStr(caster)
        local now = time()
        if caster and (now - RT.lastRescuedAt) >= 60 then
            RT.lastRescuedAt = now
            local j = Journey:GetData()
            if j then
                local z, sub = GetZoneInfo()
                j.summary.rescued = (j.summary.rescued or 0) + 1
                TouchCompanions(j, { caster })
                PushEvent(j, {
                    t = "rescued",
                    by = caster,
                    ts = now,
                    lv = (UnitLevel and UnitLevel("player")) or 1,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录雪中送炭复活：%s", caster)
            end
        end
    elseif event == "HEARTHSTONE_BOUND" or event == "GOSSIP_CLOSED" then
        Journey:CheckHearthBind(false)
    elseif event == "PLAYER_MONEY" then
        Journey:CheckMoneyMilestone(false)
    elseif event == "PLAYER_GUILD_UPDATE" then
        if not RT.guildCheckPending then
            RT.guildCheckPending = true
            C_Timer.After(1.0, function() Journey:CheckGuildChange(false) end)
        end
    elseif event == "SKILL_LINES_CHANGED" then
        if not RT.skillCheckPending then
            RT.skillCheckPending = true
            C_Timer.After(1.5, function() Journey:CheckProfessions(false) end)
        end
    elseif event == "LEARNED_SPELL_IN_TAB" then
        if not RT.spellCheckPending then
            RT.spellCheckPending = true
            C_Timer.After(1.5, function() Journey:CheckClassMilestones(false) end)
        end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        local slot = ...
        if slot == 13 or slot == 14 then
            Journey:CheckFirstTrinket(false)
        end
        Journey:CheckGearMilestones(false, slot)
        if slot == 16 then
            Journey:CheckFishingEquip()
        end
    elseif event == "PLAYER_UPDATE_RESTING" then
        Journey:FlushZoneTime()
    elseif event == "PLAYER_PVP_RANK_CHANGED" then
        Journey:CheckPvpRank(false)
    elseif event == "PLAYER_PVP_KILLS_CHANGED" then
        Journey:CheckPvpKills(false)
    elseif event == "UNIT_AURA" then
        if InCombatLockdown and InCombatLockdown() then return end
        if not RT.auraCheckPending then
            RT.auraCheckPending = true
            C_Timer.After(3.0, function() Journey:CheckSpecialAuras(false) end)
        end
    elseif event == "PLAYER_CONTROL_LOST" then
        C_Timer.After(0.4, function()
            if UnitOnTaxi and UnitOnTaxi("player") then
                RT.onTaxiTrack = true
                RT.taxiFromZone = (GetRealZoneText and GetRealZoneText()) or ""
            end
        end)
    elseif event == "PLAYER_CONTROL_GAINED" then
        if RT.onTaxiTrack then
            RT.onTaxiTrack = false
            local j = Journey:GetData()
            if j then
                j.summary.flights = (j.summary.flights or 0) + 1
                if not j.summary.hasFirstFlight then
                    j.summary.hasFirstFlight = true
                    local toZone, toSub = GetZoneInfo()
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "first_flight",
                        from = RT.taxiFromZone or "",
                        to = toZone,
                        sub = toSub ~= "" and toSub or nil,
                        ts = time(),
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                    })
                    AN.Debug("冒险日志记录人生首航：%s -> %s", RT.taxiFromZone or "?", toZone)
                end
            end
        end
    elseif event == "PLAYER_UNGHOST" then
        RT.releasedSpiritSinceDeath = true
    elseif event == "PLAYER_ALIVE" then
        C_Timer.After(0.5, function()
            if not Journey:IsRecording() then return end
            local now = time()
            if HasResurrectionSicknessSafe() then
                RT.lastDiedAt = 0
                if (now - RT.lastSpiritHealerAt) >= CFG.SPIRIT_HEALER_COOLDOWN then
                    RT.lastSpiritHealerAt = now
                    local j = Journey:GetData()
                    if j then
                        local z, sub = GetZoneInfo()
                        j.summary.spiritHealer = (j.summary.spiritHealer or 0) + 1
                        PushEvent(j, {
                            t = "spirit_healer",
                            ts = now,
                            lv = (UnitLevel and UnitLevel("player")) or 1,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                        })
                        AN.Debug("冒险日志记录向灵魂医者低头（虚弱复活）：%s", z)
                    end
                end
            elseif RT.lastDiedAt > 0 and (now - RT.lastDiedAt) <= 360 and not RT.releasedSpiritSinceDeath
                and (now - RT.lastRescuedAt) > 65 and not (UnitIsGhost and UnitIsGhost("player")) then
                -- Stood right back up on battlefield without releasing spirit or ally rez: Soulstone / Reincarnation!
                RT.lastDiedAt = 0
                local j = Journey:GetData()
                if j then
                    local z, sub = GetZoneInfo()
                    j.summary.selfRevives = (j.summary.selfRevives or 0) + 1
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "self_revive",
                        ts = now,
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录死而复生（灵魂石/先祖复生）：%s", z)
                end
            elseif not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then
                RT.lastDiedAt = 0
            end
        end)
    elseif event == "CONFIRM_SUMMON" then
        local now = time()
        if (now - RT.lastSummonAt) >= 300 then
            RT.lastSummonAt = now
            local okS, sName = pcall((C_SummonInfo and C_SummonInfo.GetSummonConfirmSummoner) or GetSummonConfirmSummoner or function() return nil end)
            local okA, aName = pcall((C_SummonInfo and C_SummonInfo.GetSummonConfirmAreaName) or GetSummonConfirmAreaName or function() return nil end)
            local summoner = okS and SafeStr(sName) or nil
            local area = okA and SafeStr(aName) or nil
            local j = Journey:GetData()
            if j then
                j.summary.summons = (j.summary.summons or 0) + 1
                if summoner then TouchCompanions(j, { summoner }) end
                if not j.summary.hasFirstSummon then
                    j.summary.hasFirstSummon = true
                    local z, sub = GetZoneInfo()
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "first_summon",
                        by = summoner,
                        to = area,
                        ts = now,
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录首次术士拉人奇遇：%s -> %s", tostring(summoner or "?"), tostring(area or "?"))
                end
            end
        end
    elseif event == "MIRROR_TIMER_START" then
        local timerName = ...
        if SafeStr(timerName) == "FATIGUE" then
            local now = time()
            if (now - RT.lastFatigueAt) >= 3600 then
                RT.lastFatigueAt = now
                local j = Journey:GetData()
                if j then
                    j.summary.fatigueAlerts = (j.summary.fatigueAlerts or 0) + 1
                    if not j.summary.hasEdgeOfWorld then
                        j.summary.hasEdgeOfWorld = true
                        local z, sub = GetZoneInfo()
                        j.summary.milestones = (j.summary.milestones or 0) + 1
                        PushEvent(j, {
                            t = "edge_of_world",
                            ts = now,
                            lv = (UnitLevel and UnitLevel("player")) or 1,
                            z = z,
                            sub = sub ~= "" and sub or nil,
                        })
                        AN.Debug("冒险日志记录试探世界边界（疲劳海域）：%s", z)
                    end
                end
            end
        end
    elseif event == "SCREENSHOT_SUCCEEDED" then
        local now = time()
        if (now - RT.lastScreenshotAt) >= 60 then
            RT.lastScreenshotAt = now
            local j = Journey:GetData()
            if j then
                local z, sub = GetZoneInfo()
                j.summary.screenshots = (j.summary.screenshots or 0) + 1
                PushEvent(j, {
                    t = "screenshot",
                    ts = now,
                    lv = (UnitLevel and UnitLevel("player")) or 1,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                    party = SnapshotPartyNames(4),
                })
                AN.Debug("冒险日志记录游戏截图记忆点：%s", z)
            end
        end
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        if not RT.inActiveBgName or RT.bgOutcomeLogged or not GetBattlefieldWinner then return end
        local okW, winner = pcall(GetBattlefieldWinner)
        winner = okW and SafeNum(winner) or nil
        if winner == nil then return end
        RT.bgOutcomeLogged = true
        local winFaction = (winner == 0 and "Horde") or (winner == 1 and "Alliance") or nil
        local j = Journey:GetData()
        if j and winFaction then
            if winFaction == AN.GetPlayerFaction() then
                j.summary.bgWins = (j.summary.bgWins or 0) + 1
                if not j.summary.hasFirstBgWin then
                    j.summary.hasFirstBgWin = true
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "milestone",
                        kind = "first_bg_win",
                        name = RT.inActiveBgName,
                        ts = time(),
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                    })
                    AN.Debug("冒险日志记录战场凯旋首胜：%s", RT.inActiveBgName)
                end
            else
                j.summary.bgLosses = (j.summary.bgLosses or 0) + 1
            end
        end
    elseif event == "BANKFRAME_OPENED" then
        local j = Journey:GetData()
        if j and not j.summary.hasVisitedBank then
            j.summary.hasVisitedBank = true
            local z, sub = GetZoneInfo()
            j.summary.milestones = (j.summary.milestones or 0) + 1
            PushEvent(j, {
                t = "milestone",
                kind = "first_bank",
                ts = time(),
                lv = (UnitLevel and UnitLevel("player")) or 1,
                z = z,
                sub = sub ~= "" and sub or nil,
            })
            AN.Debug("冒险日志记录首次踏入主城金库：%s", z)
        end
        Journey:CheckBankSlots(j and j.lastBankSlots == nil)
    elseif event == "PLAYERBANKBAGSLOTS_CHANGED" then
        Journey:CheckBankSlots(false)
    elseif event == "MAIL_SEND_SUCCESS" then
        local j = Journey:GetData()
        if j then
            j.summary.mailsSent = (j.summary.mailsSent or 0) + 1
            if not j.summary.hasFirstMailSent then
                j.summary.hasFirstMailSent = true
                local z, sub = GetZoneInfo()
                j.summary.milestones = (j.summary.milestones or 0) + 1
                PushEvent(j, {
                    t = "milestone",
                    kind = "first_mail_sent",
                    ts = time(),
                    lv = (UnitLevel and UnitLevel("player")) or 1,
                    z = z,
                    sub = sub ~= "" and sub or nil,
                })
                AN.Debug("冒险日志记录首次鸿雁寄书：%s", z)
            end
        end
    elseif event == "READY_CHECK" then
        local initiator = SafeStr(...)
        local now = time()
        if (now - RT.lastReadyCheckAt) >= 300 then
            RT.lastReadyCheckAt = now
            local j = Journey:GetData()
            if j then
                j.summary.readyChecks = (j.summary.readyChecks or 0) + 1
                if not j.summary.hasFirstReadyCheck then
                    j.summary.hasFirstReadyCheck = true
                    local z, sub = GetZoneInfo()
                    j.summary.milestones = (j.summary.milestones or 0) + 1
                    PushEvent(j, {
                        t = "first_ready_check",
                        by = initiator,
                        ts = now,
                        lv = (UnitLevel and UnitLevel("player")) or 1,
                        z = z,
                        sub = sub ~= "" and sub or nil,
                    })
                    AN.Debug("冒险日志记录首次团战就位确认：%s", z)
                end
            end
        end
    elseif event == "TIME_PLAYED_MSG" then
        local totalTime, levelTime = ...
        totalTime = SafeNum(totalTime)
        levelTime = SafeNum(levelTime)
        if totalTime then
            local j = Journey:GetData()
            if j and j.profile then
                j.profile.totalPlayedSec = totalTime
                if levelTime then j.profile.levelPlayedSec = levelTime end
            end
        end
    elseif event == "NEW_PET_ADDED" then
        local petGuid = ...
        Journey:CheckCompanionPets(false, SafeStr(petGuid))
    elseif event == "COMPANION_LEARNED" then
        C_Timer.After(0.5, function() Journey:CheckCompanionPets(false) end)
    elseif event == "BOSS_KILL" then
        local _, bossName = ...
        bossName = SafeStr(bossName)
        if bossName and Journey.activeDungeon then
            local bosses = Journey.activeDungeon.bosses
            if bosses[#bosses] ~= bossName then
                bosses[#bosses + 1] = bossName
                local freshParty = SnapshotPartyNames(Journey.activeDungeon.instType == "raid" and 10 or 4)
                if freshParty then Journey.activeDungeon.party = freshParty end
            end
        end
    elseif event == "ITEM_TEXT_READY" then
        Journey:RecordBookRead()
    elseif event == "BAG_UPDATE_DELAYED" then
        if not RT.bagCheckPending then
            RT.bagCheckPending = true
            C_Timer.After(1.5, function()
                Journey:CheckBigBag(false)
                Journey:CheckClassicKeys(false)
            end)
        end
    elseif event == "PLAYER_TALENT_UPDATE" or event == "CHARACTER_POINTS_CHANGED" then
        if not RT.talentCheckPending then
            RT.talentCheckPending = true
            C_Timer.After(1.5, function() Journey:CheckTalentRespec(false) end)
        end
    elseif event == "TRADE_SHOW" then
        RT.tradeBothAccepted = false
        local okN, n = pcall(UnitName or function() return nil end, "npc")
        RT.tradePartner = okN and SafeStr(n) or nil
    elseif event == "TRADE_ACCEPT_UPDATE" then
        local pAcc, tAcc = ...
        pAcc, tAcc = SafeNum(pAcc), SafeNum(tAcc)
        RT.tradeBothAccepted = (pAcc == 1 and tAcc == 1)
        if not RT.tradePartner then
            local okN, n = pcall(UnitName or function() return nil end, "npc")
            RT.tradePartner = okN and SafeStr(n) or nil
        end
    elseif event == "TRADE_CLOSED" then
        if RT.tradeBothAccepted and RT.tradePartner then
            local partner = RT.tradePartner
            RT.tradeBothAccepted = false
            RT.tradePartner = nil
            local now = time()
            if (now - RT.lastTradeAt) >= 3 then
                RT.lastTradeAt = now
                local j = Journey:GetData()
                if j then
                    j.summary.trades = (j.summary.trades or 0) + 1
                    TouchCompanions(j, { partner })
                    AN.Debug("冒险日志记录暖心交易羁绊：%s", partner)
                end
                -- Also detect enchanter weapon enchants applied via the "Will not be traded" slot
                C_Timer.After(1.0, function() Journey:CheckGearMilestones(false, 16) end)
            end
        else
            RT.tradeBothAccepted = false
            RT.tradePartner = nil
        end
    elseif event == "UNIT_PET" then
        C_Timer.After(0.5, function() Journey:CheckHunterPet() end)
    elseif event == "ENCOUNTER_END" then
        local _, encName, _, _, success = ...
        if success == 1 and Journey.activeDungeon and encName and encName ~= "" then
            local bosses = Journey.activeDungeon.bosses
            bosses[#bosses + 1] = encName
            local freshParty = SnapshotPartyNames(Journey.activeDungeon.instType == "raid" and 10 or 4)
            if freshParty then Journey.activeDungeon.party = freshParty end
        end
    elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
        Journey:CheckIconicLandmark()
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        Journey:FlushZoneTime()
        Journey:CheckContinentCrossing()
        Journey:RecordZoneFirst()
        Journey:CheckZonePvpBoundary(false)
        Journey:CheckIconicLandmark()
    elseif event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin = ...
        RT.playerClassEn = UnitClass and select(2, UnitClass("player")) or RT.playerClassEn
        Journey:UpdateProfile()
        if isInitialLogin or RT.sessionStartAt == 0 then
            RT.sessionStartAt = time()
            RT.sessionDateStr = date("%Y-%m-%d")
            Journey:CheckComeback()
        end
        if isInitialLogin then
            local j = Journey:GetData()
            if j then j.summary.sessions = (j.summary.sessions or 0) + 1 end
        end
        Journey:FlushZoneTime()
        Journey:CheckInstanceTransition()
        Journey:CheckContinentCrossing()
        Journey:CheckZonePvpBoundary(isInitialLogin and true or false)
        Journey:CheckIconicLandmark()
        Journey:CheckHearthBind(true)
        Journey:CheckMoneyMilestone(true)
        Journey:CheckGuildChange(true)
        Journey:CheckProfessions(true)
        Journey:CheckClassMilestones(true)
        Journey:CheckPvpRank(true)
        Journey:CheckPvpKills(true)
        Journey:CheckFirstTrinket(true)
        Journey:CheckGearMilestones(true)
        Journey:CheckBigBag(true)
        Journey:CheckClassicKeys(true)
        Journey:CheckCompanionPets(true)
        Journey:CheckTalentRespec(true)
        Journey:CheckSpecialAuras(true)
        Journey:CheckAnniversary()
        Journey:CheckHoliday()
    elseif event == "PLAYER_LOGOUT" then
        Journey:FlushZoneTime()
        Journey:FlushActiveDungeon()
        local jOut = Journey:GetData()
        if jOut and jOut.authorized then
            local lz, lsub = GetZoneInfo()
            local spot = (lsub ~= "" and lsub ~= lz) and (lz .. " · " .. lsub) or lz
            if spot ~= "" then
                jOut.summary.logoutZones[spot] = (jOut.summary.logoutZones[spot] or 0) + 1
            end
        end
    end
end)

------------------------------------------------------------------------
-- Public Controls (Opt-in Authorization, Pause/Resume, Memo, Clear)
------------------------------------------------------------------------
function Journey:Init()
    local j = self:GetData()
    if j and j.authorized and j.enabled then
        self:UpdateProfile()
        self:SyncEventRegistration()
    else
        jf:UnregisterAllEvents()
    end
end

function Journey:AuthorizeAndEnable()
    local j = self:GetData()
    if not j then return false end
    local firstAuth = not j.authorized
    j.authorized = true
    j.enabled = true
    j.authorizedAt = j.authorizedAt or time()
    j.preferredPov = j.preferredPov or "second_person"
    self:UpdateProfile()

    if firstAuth and #j.events == 0 then
        local z, sub, mapId = GetZoneInfo()
        PushEvent(j, {
            t = "start",
            ts = time(),
            lv = (UnitLevel and UnitLevel("player")) or 1,
            z = z,
            sub = sub ~= "" and sub or nil,
            mapId = mapId > 0 and mapId or nil,
        })
        if z ~= "" and not (IsInInstance and IsInInstance()) then
            j.seenZones[z] = true
            j.summary.firstZones[#j.summary.firstZones + 1] = z
        end
    end

    self:SyncEventRegistration()
    RT.sessionStartAt = time()
    RT.sessionDateStr = date("%Y-%m-%d")
    if j.deathlessStartLv == nil then
        j.deathlessStartLv = (UnitLevel and UnitLevel("player")) or 1
    end
    self:FlushZoneTime()
    j.summary.sessions = math.max(1, (j.summary.sessions or 0) + (firstAuth and 1 or 0))
    self:CheckInstanceTransition()
    self:CheckContinentCrossing()
    self:CheckZonePvpBoundary(true)
    self:CheckIconicLandmark()
    self:CheckHearthBind(true)
    self:CheckMoneyMilestone(true)
    self:CheckGuildChange(true)
    self:CheckProfessions(true)
    self:CheckClassMilestones(true)
    self:CheckPvpRank(true)
    self:CheckPvpKills(true)
    self:CheckFirstTrinket(true)
    self:CheckGearMilestones(true)
    self:CheckBigBag(true)
    self:CheckClassicKeys(true)
    self:CheckCompanionPets(true)
    self:CheckTalentRespec(true)
    self:CheckSpecialAuras(true)
    self:CheckAnniversary()
    self:CheckHoliday()
    self:RefreshWindow()
    if AN.UI and AN.UI.RefreshQuickMenu then AN.UI:RefreshQuickMenu() end

    local L = AN.L or {}
    AN.Print(L.JOURNEY_ENABLED_MSG or "Adventure Journal authorized and now recording (real-time milestones).")
    return true
end

function Journey:SetEnabled(flag)
    local j = self:GetData()
    if not j then return false end
    if flag and not j.authorized then
        -- Never bypass explicit player authorization
        self:OpenWindow()
        return false
    end
    j.enabled = flag and true or false
    if not j.enabled then
        self:FlushZoneTime()
        self:FlushActiveDungeon()
    else
        RT.currentZoneName = (GetRealZoneText and GetRealZoneText()) or ""
        RT.currentZoneEnteredAt = time()
    end
    self:SyncEventRegistration()
    self:RefreshWindow()
    if AN.UI and AN.UI.RefreshQuickMenu then AN.UI:RefreshQuickMenu() end

    local L = AN.L or {}
    AN.Print(j.enabled
        and (L.JOURNEY_RESUMED_MSG or "Adventure Journal recording resumed.")
        or (L.JOURNEY_PAUSED_MSG or "Adventure Journal recording paused (zero events active)."))
    return true
end

function Journey:AddMemo(text)
    local L = AN.L or {}
    local j = self:GetData()
    if not j or not j.authorized then
        AN.Print(L.JOURNEY_NEED_AUTH or "Please authorize Adventure Journal first (/azn journey).")
        return false
    end
    local clean = (text or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[\r\n]+", " ")
    if clean == "" then
        AN.Print(L.JOURNEY_MEMO_USAGE or "Usage: /azn note <your short adventure note>")
        return false
    end
    if #clean > 300 then clean = clean:sub(1, 300) end
    local z, sub = GetZoneInfo()
    j.summary.memos = (j.summary.memos or 0) + 1
    PushEvent(j, {
        t = "memo",
        ts = time(),
        lv = (UnitLevel and UnitLevel("player")) or 1,
        z = z,
        sub = sub ~= "" and sub or nil,
        note = clean,
    })
    AN.Print(L.JOURNEY_MEMO_OK or "Saved adventure note #%d: %s", j.summary.memos, clean)
    self:RefreshWindow()
    return true
end

function Journey:ClearAll()
    local j = self:GetData()
    if not j then return end
    self.activeDungeon = nil
    wipe(j.events)
    wipe(j.seenZones)
    wipe(j.seenItems)
    j.seenSkills = nil
    j.seenSpells = nil
    wipe(j.seenReps)
    wipe(j.seenPets)
    wipe(j.seenHolidays)
    wipe(j.seenBooks)
    wipe(j.seenBGs)
    wipe(j.seenRevenges)
    j.seenKeys = nil
    wipe(j.seenBuffs)
    wipe(j.seenLandmarks)
    j.seenSets = nil
    j.seenCompPets = nil
    wipe(j.seenReplays)
    wipe(j.seenTaxiZones)
    j.mainHand = nil
    j.deathlessStartLv = (UnitLevel and UnitLevel("player")) or 1
    j.lastSeenAt = nil
    j.lastMarathonAt = 0
    j.lastLevelUpAt = nil
    j.lastBindLoc = nil
    j.lastGuild = nil
    j.lastGuildRankIdx = nil
    j.lastPvpRank = nil
    j.lastContinent = nil
    j.lastContinentName = nil
    j.lastTalentPoints = nil
    j.lastHkCount = nil
    j.lastDkCount = nil
    j.lastBankSlots = nil
    RT.lastMoney = nil
    RT.inActiveBgName = nil
    RT.bgOutcomeLogged = false
    RT.lastDiedAt = 0
    RT.releasedSpiritSinceDeath = false
    RT.tradeBothAccepted = false
    RT.tradePartner = nil
    wipe(RT.lastBuffSeenAt)
    j.summary = {
        deaths = 0,
        fallDeaths = 0,
        swimDeaths = 0,
        spiritHealer = 0,
        selfRevives = 0,
        gearBroken = 0,
        quests = 0,
        groupQuests = 0,
        dungeons = 0,
        battlegrounds = 0,
        bgWins = 0,
        bgLosses = 0,
        milestones = 0,
        memos = 0,
        chapters = 0,
        hearths = 0,
        closeCalls = 0,
        lastStandings = 0,
        revenges = 0,
        rescued = 0,
        duelWins = 0,
        duelLosses = 0,
        flights = 0,
        taxiNodes = 0,
        continentCrossings = 0,
        booksRead = 0,
        landmarks = 0,
        keysFound = 0,
        companionPets = 0,
        worldBuffs = 0,
        roll100 = 0,
        roll1 = 0,
        fishingTrips = 0,
        summons = 0,
        fatigueAlerts = 0,
        screenshots = 0,
        mailsSent = 0,
        readyChecks = 0,
        recipesLearned = 0,
        replayedStories = 0,
        comebacks = 0,
        marathons = 0,
        midnightCrossings = 0,
        longestSession = 0,
        longestSessionDate = "",
        bestDeathlessLevels = 0,
        maxOverlevelKill = 0,
        dishonorableKills = 0,
        respecs = 0,
        trades = 0,
        rareKills = 0,
        discovered = 0,
        auctionSales = 0,
        auctionBuys = 0,
        sessions = 0,
        restTime = 0,
        wildTime = 0,
        maxGoldTier = 0,
        maxBagTier = 0,
        maxHkTier = 0,
        maxDeathlessTier = 0,
        maxAnniversaryTier = 0,
        maxRecipeTier = 0,
        hasFirstEpic = false,
        hasFirstRareWeapon = false,
        hasFirstTrinket = false,
        hasFirstShoulder = false,
        hasFirstHelm = false,
        hasFirstTabard = false,
        hasFirstEnchant = false,
        hasFullRareGear = false,
        hasFirstFishing = false,
        hasFirstParty = false,
        hasFirstRaidGroup = false,
        hasFirstBgWin = false,
        hasFirstSummon = false,
        hasEdgeOfWorld = false,
        hasVisitedBank = false,
        hasFirstMailSent = false,
        hasFirstContested = false,
        hasFirstHostile = false,
        hasFirstTaxiUnlock = false,
        hasFirstMidnight = false,
        hasFirstReadyCheck = false,
        hasFirstRecipe = false,
        hasGiantSlayer = false,
        hasCoronation = false,
        hasFirstFlight = false,
        hasFirstCrossing = false,
        hasFirstCraft = false,
        hasFirstAuctionSale = false,
        hasFirstAuctionWin = false,
        zoneTime = {},
        logoutZones = {},
        fishingZones = {},
        unlockedFlightZones = {},
        timeBuckets = { dawn = 0, day = 0, evening = 0, latenight = 0 },
        activeDays = {},
        nemesis = {},
        pvpNemesis = {},
        companions = {},
        firstZones = {},
    }
    j.profile = nil
    if j.authorized then
        self:UpdateProfile()
    end
    self:RefreshWindow()
    local L = AN.L or {}
    AN.Print(L.JOURNEY_CLEARED_MSG or "Cleared Adventure Journal records for this character.")
end

------------------------------------------------------------------------
-- O(N) RFC-8259 JSON Exporter (Zero Quadratic Concatenation Lag)
------------------------------------------------------------------------
local JSON_ESCAPES = {
    ["\\"] = "\\\\",
    ['"']  = '\\"',
    ["\b"] = "\\b",
    ["\f"] = "\\f",
    ["\n"] = "\\n",
    ["\r"] = "\\r",
    ["\t"] = "\\t",
}

local function EscapeJSON(s)
    return '"' .. tostring(s or ""):gsub('[\\"\b\f\n\r\t]', JSON_ESCAPES):gsub("[%z\1-\31]", function(c)
        return string.format("\\u%04x", string.byte(c))
    end) .. '"'
end

local function EncodeJSONValue(val, buf)
    local vt = type(val)
    if vt == "string" then
        buf[#buf + 1] = EscapeJSON(val)
    elseif vt == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            buf[#buf + 1] = "0"
        else
            buf[#buf + 1] = tostring(val)
        end
    elseif vt == "boolean" then
        buf[#buf + 1] = val and "true" or "false"
    elseif vt == "table" then
        -- Detect array vs object cleanly
        local n = #val
        local isArr = true
        local count = 0
        for k in pairs(val) do
            count = count + 1
            if type(k) ~= "number" or k < 1 or k > n or math.floor(k) ~= k then
                isArr = false
                break
            end
        end
        if isArr and count == n then
            buf[#buf + 1] = "["
            for i = 1, n do
                if i > 1 then buf[#buf + 1] = "," end
                EncodeJSONValue(val[i], buf)
            end
            buf[#buf + 1] = "]"
        else
            local keys = {}
            for k in pairs(val) do
                if type(k) == "string" then keys[#keys + 1] = k end
            end
            table.sort(keys)
            buf[#buf + 1] = "{"
            for i = 1, #keys do
                if i > 1 then buf[#buf + 1] = "," end
                local k = keys[i]
                buf[#buf + 1] = EscapeJSON(k)
                buf[#buf + 1] = ":"
                EncodeJSONValue(val[k], buf)
            end
            buf[#buf + 1] = "}"
        end
    else
        buf[#buf + 1] = "null"
    end
end

function Journey:BuildExportJSON(digestMode)
    local j = self:GetData()
    if not j or not j.authorized then return "", 0 end
    self:UpdateProfile()
    self:FlushZoneTime()

    local isDigest = (digestMode == true)
    local priv = j.privacy or {}
    local maskParty = priv.anonymizeParty == true
    local hideRealm = priv.hideRealm == true
    local isEn = (AN.UI_LOCALE == "enUS")

    -- Consistent deterministic alias tables for anonymized players (allies & rivals)
    local aliasMap, aliasCount = {}, 0
    local function MapCompanion(name)
        if not maskParty or not name then return name end
        if not aliasMap[name] then
            aliasCount = aliasCount + 1
            aliasMap[name] = (isEn and "Companion #" or "战友") .. tostring(aliasCount)
        end
        return aliasMap[name]
    end
    local rivalMap, rivalCount = {}, 0
    local function MapRival(name)
        if not maskParty or not name then return name end
        if not rivalMap[name] then
            rivalCount = rivalCount + 1
            rivalMap[name] = (isEn and "Rival #" or "宿敌") .. tostring(rivalCount)
        end
        return rivalMap[name]
    end

    local prof = {}
    if j.profile then
        for k, v in pairs(j.profile) do prof[k] = v end
    end
    if hideRealm then prof.realm = "" end

    -- Prepare sanitized companion & nemesis rankings
    local topNemesis = TopNMap(j.summary.nemesis, 10)
    local rawPvpNem = TopNMap(j.summary.pvpNemesis, 10)
    local topPvpNem = {}
    for i = 1, #rawPvpNem do
        topPvpNem[i] = { name = MapRival(rawPvpNem[i].name), count = rawPvpNem[i].count }
    end
    local rawComp = TopNMap(j.summary.companions, 15)
    local topComp = {}
    for i = 1, #rawComp do
        topComp[i] = { name = MapCompanion(rawComp[i].name), count = rawComp[i].count }
    end

    -- Collect completed public narration node IDs for seamless continuity
    local narrated = {}
    if AN.chardb and AN.chardb.nodes then
        for nid, rec in pairs(AN.chardb.nodes) do
            if rec and rec.state == "completed" then
                narrated[#narrated + 1] = nid
            end
        end
        table.sort(narrated)
    end

    -- Build sanitized event list (Digest mode collapses routine quest_done into summary.questsByZone to keep EditBox copy crisp!)
    local outEvents = {}
    local questsByZoneMap = {}
    for i = 1, #j.events do
        local src = j.events[i]
        if src.t == "quest_done" and src.z and src.z ~= "" then
            questsByZoneMap[src.z] = (questsByZoneMap[src.z] or 0) + 1
        end
        local keep = true
        if isDigest then
            if src.t == "quest_done" then
                keep = false
            elseif src.t == "level" and ((src.lv or 0) % 5 ~= 0) and (src.lv or 0) ~= 60 then
                keep = false
            elseif src.t == "death" and (src.cnt or 1) < 2 and not src.cause and not src.pvp then
                keep = false
            end
        end
        if keep then
            local ev = {}
            for k, v in pairs(src) do
                if k == "party" and type(v) == "table" then
                    local p = {}
                    for pi = 1, #v do p[pi] = MapCompanion(v[pi]) end
                    ev.party = p
                elseif k == "by" then
                    ev.by = MapCompanion(v)
                elseif k == "vs" then
                    ev.vs = MapCompanion(v)
                elseif k == "k" and src.pvp then
                    ev.k = MapRival(v)
                else
                    ev[k] = v
                end
            end
            outEvents[#outEvents + 1] = ev
        end
    end

    -- Optional account family tree (other authorized characters on this account; omitted when anonymizeParty is ON)
    local familyArr = {}
    if not maskParty and AN.db and type(AN.db.journeyFamily) == "table" then
        local selfKey = (j.profile and j.profile.name or "") .. "-" .. (j.profile and j.profile.realm or "")
        for fk, rec in pairs(AN.db.journeyFamily) do
            if fk ~= selfKey and type(rec) == "table" and rec.name then
                familyArr[#familyArr + 1] = {
                    name = rec.name,
                    realm = hideRealm and "" or (rec.realm or ""),
                    faction = rec.faction or "",
                    race = rec.race or "",
                    class = rec.class or "",
                    classEn = rec.classEn or "",
                    level = rec.level or 1,
                }
            end
        end
        table.sort(familyArr, function(a, b)
            if a.level ~= b.level then return a.level > b.level end
            return a.name < b.name
        end)
    end

    local activeDaysList = {}
    for d in pairs(j.summary.activeDays or {}) do
        activeDaysList[#activeDaysList + 1] = d
    end
    table.sort(activeDaysList)
    local topZoneTime = TopNMap(j.summary.zoneTime, 15)

    local curWep = GetSlotItemNameSafe(16)
    local curTalents = GetTalentSummarySafe()
    if curWep then prof.currentWeapon = curWep end
    if curTalents then prof.currentTalents = curTalents end

    local payload = {
        format = "azeroth_narrator_journey_v2",
        exportMode = isDigest and "digest" or "full",
        addonVersion = AN.VERSION or "0.3.0",
        exportedAt = date("!%Y-%m-%dT%H:%M:%SZ"),
        bookPrefs = {
            pov = j.preferredPov or "second_person",
            locale = (AN.GetEffectiveLocale and AN.GetEffectiveLocale()) or "zhCN",
            tagline = j.bookTagline or "",
        },
        profile = prof,
        family = #familyArr > 0 and familyArr or nil,
        summary = {
            deaths = j.summary.deaths or 0,
            fallDeaths = j.summary.fallDeaths or 0,
            swimDeaths = j.summary.swimDeaths or 0,
            spiritHealer = j.summary.spiritHealer or 0,
            selfRevives = j.summary.selfRevives or 0,
            gearBroken = j.summary.gearBroken or 0,
            quests = j.summary.quests or 0,
            groupQuests = j.summary.groupQuests or 0,
            dungeons = j.summary.dungeons or 0,
            battlegrounds = j.summary.battlegrounds or 0,
            bgWins = j.summary.bgWins or 0,
            bgLosses = j.summary.bgLosses or 0,
            milestones = j.summary.milestones or 0,
            memos = j.summary.memos or 0,
            chapters = j.summary.chapters or 0,
            hearths = j.summary.hearths or 0,
            closeCalls = j.summary.closeCalls or 0,
            lastStandings = j.summary.lastStandings or 0,
            revenges = j.summary.revenges or 0,
            rescued = j.summary.rescued or 0,
            duelWins = j.summary.duelWins or 0,
            duelLosses = j.summary.duelLosses or 0,
            flights = j.summary.flights or 0,
            taxiNodes = j.summary.taxiNodes or 0,
            continentCrossings = j.summary.continentCrossings or 0,
            booksRead = j.summary.booksRead or 0,
            landmarks = j.summary.landmarks or 0,
            keysFound = j.summary.keysFound or 0,
            companionPets = j.summary.companionPets or 0,
            worldBuffs = j.summary.worldBuffs or 0,
            roll100 = j.summary.roll100 or 0,
            roll1 = j.summary.roll1 or 0,
            fishingTrips = j.summary.fishingTrips or 0,
            summons = j.summary.summons or 0,
            fatigueAlerts = j.summary.fatigueAlerts or 0,
            screenshots = j.summary.screenshots or 0,
            mailsSent = j.summary.mailsSent or 0,
            readyChecks = j.summary.readyChecks or 0,
            recipesLearned = j.summary.recipesLearned or 0,
            replayedStories = j.summary.replayedStories or 0,
            comebacks = j.summary.comebacks or 0,
            marathons = j.summary.marathons or 0,
            midnightCrossings = j.summary.midnightCrossings or 0,
            longestSession = j.summary.longestSession or 0,
            longestSessionDate = j.summary.longestSessionDate or "",
            bestDeathlessLevels = j.summary.bestDeathlessLevels or 0,
            maxOverlevelKill = j.summary.maxOverlevelKill or 0,
            dishonorableKills = j.summary.dishonorableKills or 0,
            respecs = j.summary.respecs or 0,
            trades = j.summary.trades or 0,
            rareKills = j.summary.rareKills or 0,
            discovered = j.summary.discovered or 0,
            auctionSales = j.summary.auctionSales or 0,
            auctionBuys = j.summary.auctionBuys or 0,
            maxBagTier = j.summary.maxBagTier or 0,
            maxHkTier = j.summary.maxHkTier or 0,
            sessions = j.summary.sessions or 0,
            restTime = j.summary.restTime or 0,
            wildTime = j.summary.wildTime or 0,
            activeDayCount = #activeDaysList,
            firstDay = activeDaysList[1] or "",
            lastDay = activeDaysList[#activeDaysList] or "",
            hearthInn = j.lastBindLoc or "",
            zoneTime = topZoneTime,
            logoutZones = TopNMap(j.summary.logoutZones, 5),
            fishingZones = TopNMap(j.summary.fishingZones, 5),
            questsByZone = TopNMap(questsByZoneMap, 25),
            unlockedFlightZones = j.summary.unlockedFlightZones or {},
            timeBuckets = j.summary.timeBuckets or {},
            firstZones = j.summary.firstZones or {},
            nemesis = topNemesis,
            pvpNemesis = topPvpNem,
            companions = topComp,
        },
        narratedNodes = isDigest and nil or narrated,
        narratedCount = #narrated,
        totalRecordedEvents = #j.events,
        events = outEvents,
    }

    local buf = {}
    EncodeJSONValue(payload, buf)
    return table.concat(buf), #outEvents
end

------------------------------------------------------------------------
-- Tavern Gold Opt-In Authorization & Export Window
------------------------------------------------------------------------
local function StyleGoldBtn(b, primary)
    if not b then return end
    if b.SetBackdrop then
        if primary then
            b:SetBackdropColor(0.32, 0.21, 0.08, 0.95)
            b:SetBackdropBorderColor(0.95, 0.76, 0.34, 0.95)
        else
            b:SetBackdropColor(0.14, 0.10, 0.06, 0.90)
            b:SetBackdropBorderColor(0.68, 0.52, 0.25, 0.65)
        end
    end
    if b.txt then
        b.txt:SetTextColor(primary and 1.0 or 0.92, primary and 0.90 or 0.82, primary and 0.62 or 0.58)
    end
end

local function MakeGoldBtn(parent, label, width, height, onClick, primary)
    local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetSize(width or 96, height or 24)
    if b.SetBackdrop then
        b:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
    end
    local txt = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    txt:SetPoint("CENTER", 0, 0)
    txt:SetText(label)
    b.txt = txt
    StyleGoldBtn(b, primary)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:SetColorTexture(0.95, 0.76, 0.34, 0.24)
    b:SetScript("OnClick", onClick)
    return b
end

local function MakeCheckToggle(parent, label, onToggle)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    local txt = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    txt:SetTextColor(0.90, 0.84, 0.70)
    txt:SetText(label)
    cb.txt = txt
    cb:SetScript("OnClick", function(self)
        if onToggle then onToggle(self:GetChecked() and true or false) end
    end)
    return cb
end

function Journey:BuildWindow()
    if self.win then return self.win end

    local f = CreateFrame("Frame", "AzerothNarratorJourneyFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(548, 548)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "AzerothNarratorJourneyFrame")

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.06, 0.045, 0.03, 0.96)
        f:SetBackdropBorderColor(0.80, 0.62, 0.30, 0.96)
    end

    -- Top amber hearth glow
    local sheen = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    sheen:SetPoint("TOPLEFT", 5, -5)
    sheen:SetPoint("TOPRIGHT", -5, -5)
    sheen:SetHeight(48)
    sheen:SetColorTexture(0.32, 0.19, 0.06, 0.28)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(26, 26)
    icon:SetPoint("TOPLEFT", 14, -12)
    icon:SetTexture(CUSTOM_ICON_PATH)
    icon:SetTexCoord(0.02, 0.98, 0.02, 0.98)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 9, 1)
    title:SetTextColor(0.98, 0.84, 0.48)
    f.title = title

    local closeBtn = MakeGoldBtn(f, "×", 24, 22, function() f:Hide() end, false)
    closeBtn:SetPoint("TOPRIGHT", -12, -12)

    local hdrSep = f:CreateTexture(nil, "ARTWORK")
    hdrSep:SetPoint("TOPLEFT", 12, -45)
    hdrSep:SetPoint("TOPRIGHT", -12, -45)
    hdrSep:SetHeight(1)
    hdrSep:SetColorTexture(0.76, 0.58, 0.28, 0.38)

    --------------------------------------------------------------------
    -- View 1: Opt-In Authorization Consent Panel
    --------------------------------------------------------------------
    local authBox = CreateFrame("Frame", nil, f)
    authBox:SetPoint("TOPLEFT", 18, -56)
    authBox:SetPoint("BOTTOMRIGHT", -18, 18)
    f.authBox = authBox

    local authLead = authBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    authLead:SetPoint("TOPLEFT", 4, -8)
    authLead:SetPoint("TOPRIGHT", -4, -8)
    authLead:SetJustifyH("LEFT")
    authLead:SetSpacing(4)
    authLead:SetTextColor(0.98, 0.86, 0.54)
    authBox.lead = authLead

    local authBody = authBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    authBody:SetPoint("TOPLEFT", authLead, "BOTTOMLEFT", 0, -12)
    authBody:SetPoint("TOPRIGHT", authLead, "BOTTOMRIGHT", 0, -12)
    authBody:SetJustifyH("LEFT")
    authBody:SetSpacing(4)
    authBody:SetTextColor(0.92, 0.87, 0.76)
    authBox.body = authBody

    local authPromise = authBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    authPromise:SetPoint("TOPLEFT", authBody, "BOTTOMLEFT", 0, -16)
    authPromise:SetPoint("TOPRIGHT", authBody, "BOTTOMRIGHT", 0, -16)
    authPromise:SetJustifyH("LEFT")
    authPromise:SetSpacing(4)
    authPromise:SetTextColor(0.68, 0.86, 0.64)
    authBox.promise = authPromise

    local btnAccept = MakeGoldBtn(authBox, "", 190, 28, function()
        Journey:AuthorizeAndEnable()
    end, true)
    btnAccept:SetPoint("BOTTOMLEFT", 4, 10)
    authBox.btnAccept = btnAccept

    local btnDecline = MakeGoldBtn(authBox, "", 110, 28, function()
        f:Hide()
    end, false)
    btnDecline:SetPoint("LEFT", btnAccept, "RIGHT", 10, 0)
    authBox.btnDecline = btnDecline

    --------------------------------------------------------------------
    -- View 2: Active Journal Overview + Quick Memo + Export Box
    --------------------------------------------------------------------
    local mainBox = CreateFrame("Frame", nil, f)
    mainBox:SetPoint("TOPLEFT", 16, -54)
    mainBox:SetPoint("BOTTOMRIGHT", -16, 14)
    f.mainBox = mainBox

    local statusTxt = mainBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusTxt:SetPoint("TOPLEFT", 2, -4)
    statusTxt:SetJustifyH("LEFT")
    mainBox.statusTxt = statusTxt

    local btnToggle = MakeGoldBtn(mainBox, "", 86, 20, function()
        Journey:SetEnabled(not Journey:IsRecording())
    end, false)
    btnToggle:SetPoint("TOPRIGHT", -88, -1)
    mainBox.btnToggle = btnToggle

    local btnClear = MakeGoldBtn(mainBox, "", 82, 20, function()
        local now = GetTime()
        if now < Journey.confirmClearUntil then
            Journey.confirmClearUntil = 0
            Journey:ClearAll()
        else
            Journey.confirmClearUntil = now + 5
            Journey:RefreshWindow()
        end
    end, false)
    btnClear:SetPoint("TOPRIGHT", 0, -1)
    mainBox.btnClear = btnClear

    -- Stats summary panel (3 compact lines: milestones + nemesis/ally/crit + beloved zone/exploration/flights)
    local statCard = CreateFrame("Frame", nil, mainBox, BackdropTemplateMixin and "BackdropTemplate" or nil)
    statCard:SetPoint("TOPLEFT", 0, -26)
    statCard:SetPoint("TOPRIGHT", 0, -26)
    statCard:SetHeight(74)
    if statCard.SetBackdrop then
        statCard:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        statCard:SetBackdropColor(0.10, 0.075, 0.05, 0.85)
        statCard:SetBackdropBorderColor(0.62, 0.46, 0.22, 0.45)
    end
    local statLine1 = statCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statLine1:SetPoint("TOPLEFT", 10, -8)
    statLine1:SetPoint("TOPRIGHT", -10, -8)
    statLine1:SetJustifyH("LEFT")
    statLine1:SetTextColor(0.95, 0.88, 0.72)
    mainBox.statLine1 = statLine1

    local statLine2 = statCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statLine2:SetPoint("TOPLEFT", statLine1, "BOTTOMLEFT", 0, -5)
    statLine2:SetPoint("TOPRIGHT", statLine1, "BOTTOMRIGHT", 0, -5)
    statLine2:SetJustifyH("LEFT")
    statLine2:SetTextColor(0.84, 0.70, 0.42)
    mainBox.statLine2 = statLine2

    local statLine3 = statCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statLine3:SetPoint("TOPLEFT", statLine2, "BOTTOMLEFT", 0, -5)
    statLine3:SetPoint("TOPRIGHT", statLine2, "BOTTOMRIGHT", 0, -5)
    statLine3:SetJustifyH("LEFT")
    statLine3:SetTextColor(0.76, 0.72, 0.58)
    mainBox.statLine3 = statLine3

    -- Quick Memo / Chapter input bar
    local memoWrap = CreateFrame("Frame", nil, mainBox, BackdropTemplateMixin and "BackdropTemplate" or nil)
    memoWrap:SetPoint("TOPLEFT", 0, -108)
    memoWrap:SetPoint("TOPRIGHT", -156, -108)
    memoWrap:SetHeight(24)
    if memoWrap.SetBackdrop then
        memoWrap:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        memoWrap:SetBackdropColor(0.04, 0.03, 0.02, 0.92)
        memoWrap:SetBackdropBorderColor(0.60, 0.45, 0.22, 0.55)
    end
    local memoEdit = CreateFrame("EditBox", nil, memoWrap)
    memoEdit:SetPoint("TOPLEFT", 6, -3)
    memoEdit:SetPoint("BOTTOMRIGHT", -6, 3)
    memoEdit:SetFontObject("GameFontHighlightSmall")
    memoEdit:SetAutoFocus(false)
    memoEdit:SetMaxLetters(160)
    memoEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    memoEdit:SetScript("OnEnterPressed", function(self)
        local txt = self:GetText()
        if txt and txt ~= "" and Journey:AddMemo(txt) then
            self:SetText("")
            self:ClearFocus()
        end
    end)
    mainBox.memoEdit = memoEdit

    local btnMemo = MakeGoldBtn(mainBox, "", 72, 24, function()
        local txt = memoEdit:GetText()
        if txt and txt ~= "" and Journey:AddMemo(txt) then
            memoEdit:SetText("")
            memoEdit:ClearFocus()
        end
    end, false)
    btnMemo:SetPoint("LEFT", memoWrap, "RIGHT", 6, 0)
    mainBox.btnMemo = btnMemo

    local btnChapter = MakeGoldBtn(mainBox, "", 72, 24, function()
        local txt = memoEdit:GetText()
        if txt and txt ~= "" and Journey:AddChapter(txt) then
            memoEdit:SetText("")
            memoEdit:ClearFocus()
        end
    end, false)
    btnChapter:SetPoint("LEFT", btnMemo, "RIGHT", 6, 0)
    mainBox.btnChapter = btnChapter

    -- Book persona / subtitle input bar
    local tagWrap = CreateFrame("Frame", nil, mainBox, BackdropTemplateMixin and "BackdropTemplate" or nil)
    tagWrap:SetPoint("TOPLEFT", 0, -138)
    tagWrap:SetPoint("TOPRIGHT", -82, -138)
    tagWrap:SetHeight(24)
    if tagWrap.SetBackdrop then
        tagWrap:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        tagWrap:SetBackdropColor(0.04, 0.03, 0.02, 0.92)
        tagWrap:SetBackdropBorderColor(0.55, 0.42, 0.20, 0.48)
    end
    local tagEdit = CreateFrame("EditBox", nil, tagWrap)
    tagEdit:SetPoint("TOPLEFT", 6, -3)
    tagEdit:SetPoint("BOTTOMRIGHT", -6, 3)
    tagEdit:SetFontObject("GameFontHighlightSmall")
    tagEdit:SetAutoFocus(false)
    tagEdit:SetMaxLetters(90)
    tagEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    tagEdit:SetScript("OnEnterPressed", function(self)
        Journey:SetBookTagline(self:GetText())
        self:ClearFocus()
    end)
    mainBox.tagEdit = tagEdit

    local btnTag = MakeGoldBtn(mainBox, "", 76, 24, function()
        Journey:SetBookTagline(tagEdit:GetText())
        tagEdit:ClearFocus()
    end, false)
    btnTag:SetPoint("LEFT", tagWrap, "RIGHT", 6, 0)
    mainBox.btnTag = btnTag

    -- Dual-Tab Switcher (Timeline Preview | Export JSON) + Soft Milestone Toast Toggle
    Journey.activeTab = Journey.activeTab or "timeline"
    local tabTimeline = MakeGoldBtn(mainBox, "", 112, 23, function()
        Journey.activeTab = "timeline"
        Journey:RefreshWindow()
    end, true)
    tabTimeline:SetPoint("TOPLEFT", 0, -169)
    mainBox.tabTimeline = tabTimeline

    local tabExport = MakeGoldBtn(mainBox, "", 112, 23, function()
        Journey.activeTab = "export"
        Journey:RefreshWindow()
    end, false)
    tabExport:SetPoint("LEFT", tabTimeline, "RIGHT", 6, 0)
    mainBox.tabExport = tabExport

    local cbToast = MakeCheckToggle(mainBox, "", function(checked)
        local j = Journey:GetData()
        if j then j.notifyMilestones = checked end
    end)
    cbToast:SetPoint("LEFT", tabExport, "RIGHT", 16, 0)
    mainBox.cbToast = cbToast

    -- Tab Panel 1: Readable In-Game Chronicle Timeline
    local timelinePanel = CreateFrame("Frame", nil, mainBox)
    timelinePanel:SetPoint("TOPLEFT", 0, -198)
    timelinePanel:SetPoint("BOTTOMRIGHT", 0, 24)
    mainBox.timelinePanel = timelinePanel

    local tlWrap = CreateFrame("Frame", nil, timelinePanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    tlWrap:SetAllPoints(timelinePanel)
    if tlWrap.SetBackdrop then
        tlWrap:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        tlWrap:SetBackdropColor(0.035, 0.028, 0.02, 0.95)
        tlWrap:SetBackdropBorderColor(0.62, 0.46, 0.22, 0.55)
    end

    local tlScroll = CreateFrame("ScrollFrame", "AzerothNarratorJourneyTimelineScroll", tlWrap, "UIPanelScrollFrameTemplate")
    tlScroll:SetPoint("TOPLEFT", 8, -8)
    tlScroll:SetPoint("BOTTOMRIGHT", -26, 8)

    local tlChild = CreateFrame("Frame", nil, tlScroll)
    tlChild:SetSize(468, 220)
    tlScroll:SetScrollChild(tlChild)
    mainBox.tlChild = tlChild

    local tlText = tlChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tlText:SetPoint("TOPLEFT", 2, -2)
    tlText:SetWidth(464)
    tlText:SetJustifyH("LEFT")
    tlText:SetJustifyV("TOP")
    tlText:SetSpacing(5)
    mainBox.tlText = tlText

    -- Tab Panel 2: Export Controls (Privacy + Digest Mode + Generate) & JSON EditBox
    local exportPanel = CreateFrame("Frame", nil, mainBox)
    exportPanel:SetPoint("TOPLEFT", 0, -198)
    exportPanel:SetPoint("BOTTOMRIGHT", 0, 24)
    mainBox.exportPanel = exportPanel

    local cbParty = MakeCheckToggle(exportPanel, "", function(checked)
        local j = Journey:GetData()
        if j then j.privacy.anonymizeParty = checked end
    end)
    cbParty:SetPoint("TOPLEFT", -2, -1)
    mainBox.cbParty = cbParty

    local cbRealm = MakeCheckToggle(exportPanel, "", function(checked)
        local j = Journey:GetData()
        if j then j.privacy.hideRealm = checked end
    end)
    cbRealm:SetPoint("LEFT", cbParty.txt, "RIGHT", 10, 0)
    mainBox.cbRealm = cbRealm

    local cbDigest = MakeCheckToggle(exportPanel, "", function(checked)
        local j = Journey:GetData()
        if j then j.exportDigest = checked end
    end)
    cbDigest:SetPoint("LEFT", cbRealm.txt, "RIGHT", 10, 0)
    mainBox.cbDigest = cbDigest

    local btnGen = MakeGoldBtn(exportPanel, "", 102, 23, function()
        Journey:PopulateExportBox()
    end, true)
    btnGen:SetPoint("TOPRIGHT", 0, 0)
    mainBox.btnGen = btnGen

    local scrollWrap = CreateFrame("Frame", nil, exportPanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    scrollWrap:SetPoint("TOPLEFT", 0, -28)
    scrollWrap:SetPoint("BOTTOMRIGHT", 0, 0)
    if scrollWrap.SetBackdrop then
        scrollWrap:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        scrollWrap:SetBackdropColor(0.03, 0.025, 0.02, 0.95)
        scrollWrap:SetBackdropBorderColor(0.62, 0.46, 0.22, 0.55)
    end

    local scroll = CreateFrame("ScrollFrame", "AzerothNarratorJourneyScroll", scrollWrap, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)

    local exportBox = CreateFrame("EditBox", nil, scroll)
    exportBox:SetMultiLine(true)
    exportBox:SetFontObject("ChatFontSmall")
    exportBox:SetWidth(464)
    exportBox:SetAutoFocus(false)
    exportBox:SetTextColor(0.92, 0.88, 0.78)
    exportBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    scroll:SetScrollChild(exportBox)
    mainBox.exportBox = exportBox

    local exportHint = mainBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    exportHint:SetPoint("BOTTOMLEFT", 2, 4)
    exportHint:SetPoint("BOTTOMRIGHT", -2, 4)
    exportHint:SetJustifyH("LEFT")
    exportHint:SetTextColor(0.76, 0.68, 0.52)
    mainBox.exportHint = exportHint

    f:Hide()
    self.win = f
    return f
end

function Journey:PopulateExportBox()
    if not self.win or not self.win.mainBox then return end
    self.activeTab = "export"
    local j = self:GetData()
    local digest = (j and j.exportDigest ~= false) and true or false
    local json, evCount = self:BuildExportJSON(digest)
    local mb = self.win.mainBox
    if mb.timelinePanel then mb.timelinePanel:Hide() end
    if mb.exportPanel then mb.exportPanel:Show() end
    StyleGoldBtn(mb.tabTimeline, false)
    StyleGoldBtn(mb.tabExport, true)
    mb.exportBox:SetText(json or "")
    mb.exportBox:SetFocus()
    mb.exportBox:HighlightText()
    local L = AN.L or {}
    local kb = (#(json or "")) / 1024
    local modeTag = digest and (L.JOURNEY_MODE_DIGEST or "Digest") or (L.JOURNEY_MODE_FULL or "Full")
    mb.exportHint:SetText(string.format(L.JOURNEY_EXPORT_READY or "[%s] Generated %d events (%.1f KB) — Press Ctrl+C to copy.", modeTag, evCount or 0, kb))
end

function Journey:RefreshWindow()
    if not self.win then return end
    local f = self.win
    local L = AN.L or {}
    local j = self:GetData()
    if not j then return end

    f.title:SetText(L.JOURNEY_TITLE or "Personal Adventure Chronicle")

    if not j.authorized then
        f.authBox:Show()
        f.mainBox:Hide()
        f.authBox.lead:SetText(L.JOURNEY_AUTH_LEAD or "Authorize Personal Adventure Journal?")
        f.authBox.body:SetText(L.JOURNEY_AUTH_BODY or "")
        f.authBox.promise:SetText(L.JOURNEY_AUTH_PROMISE or "")
        f.authBox.btnAccept.txt:SetText(L.JOURNEY_AUTH_ACCEPT or "Authorize & Enable")
        f.authBox.btnDecline.txt:SetText(L.JOURNEY_AUTH_DECLINE or "Not Now")
        return
    end

    f.authBox:Hide()
    f.mainBox:Show()
    local mb = f.mainBox

    local rec = self:IsRecording()
    mb.statusTxt:SetText(rec
        and ("|cff6ee07a[" .. (L.ON or "ON") .. "]|r " .. (L.JOURNEY_STATUS_ON or "Recording real-time milestones (2nd-person POV)"))
        or  ("|cff999999[" .. (L.OFF or "OFF") .. "]|r " .. (L.JOURNEY_STATUS_OFF or "Paused (zero events active)")))
    mb.btnToggle.txt:SetText(rec and (L.JOURNEY_BTN_PAUSE or "Pause") or (L.JOURNEY_BTN_RESUME or "Resume"))
    mb.btnClear.txt:SetText((GetTime() < self.confirmClearUntil)
        and (L.JOURNEY_BTN_CONFIRM_CLEAR or "Confirm?")
        or  (L.JOURNEY_BTN_CLEAR or "Clear"))

    local s = j.summary
    local zoneCnt = #(s.firstZones or {})
    mb.statLine1:SetText(string.format(
        L.JOURNEY_STAT_1 or "Zones: %d  |  Quests: %d  |  Dungeons: %d  |  Deaths: %d  |  Milestones: %d  |  Notes: %d",
        zoneCnt, s.quests or 0, s.dungeons or 0, s.deaths or 0, s.milestones or 0, s.memos or 0))

    local topNem = TopNMap(s.nemesis, 1)[1]
    local topAlly = TopNMap(s.companions, 1)[1]
    local topZone = TopNMap(s.zoneTime, 1)[1]
    local none = L.NONE or "none"
    local isEn = (AN.UI_LOCALE == "enUS")
    local nemStr = topNem and (topNem.name .. "×" .. topNem.count) or none
    local allyStr = topAlly and (topAlly.name .. "×" .. topAlly.count) or none
    local bindStr = SafeStr(j.lastBindLoc) or none
    local favZoneStr = topZone and (topZone.name .. " " .. FormatDurationShort(topZone.count, isEn)) or none
    mb.statLine2:SetText(string.format(
        L.JOURNEY_STAT_2 or "Top Nemesis: %s  |  Top Ally: %s  |  Hearth Inn: %s",
        nemStr, allyStr, bindStr))
    if mb.statLine3 then
        mb.statLine3:SetText(string.format(
            L.JOURNEY_STAT_3 or "Beloved Zone: %s  |  Discovered: %d  |  Flights: %d  |  Events: %d",
            favZoneStr, s.discovered or 0, s.flights or 0, #j.events))
    end

    mb.btnMemo.txt:SetText(L.JOURNEY_BTN_MEMO or "Add Note")
    if mb.btnChapter then mb.btnChapter.txt:SetText(L.JOURNEY_BTN_CHAPTER or "Chapter") end
    if mb.btnTag then mb.btnTag.txt:SetText(L.JOURNEY_BTN_TAGLINE or "Save Motto") end
    if mb.tagEdit and not mb.tagEdit:HasFocus() then
        mb.tagEdit:SetText(j.bookTagline or "")
    end

    local tab = self.activeTab or "timeline"
    mb.tabTimeline.txt:SetText(L.JOURNEY_TAB_TIMELINE or "Chronicle Timeline")
    mb.tabExport.txt:SetText(L.JOURNEY_TAB_EXPORT or "Export JSON")
    StyleGoldBtn(mb.tabTimeline, tab == "timeline")
    StyleGoldBtn(mb.tabExport, tab == "export")

    mb.cbToast.txt:SetText(L.JOURNEY_TOAST_OPT or "Highlight whisper")
    mb.cbToast:SetChecked(j.notifyMilestones ~= false)
    mb.cbParty.txt:SetText(L.JOURNEY_PRIV_PARTY or "Mask allies")
    mb.cbRealm.txt:SetText(L.JOURNEY_PRIV_REALM or "Hide realm")
    mb.cbDigest.txt:SetText(L.JOURNEY_EXPORT_DIGEST or "Digest")
    mb.cbParty:SetChecked(j.privacy and j.privacy.anonymizeParty == true)
    mb.cbRealm:SetChecked(j.privacy and j.privacy.hideRealm == true)
    mb.cbDigest:SetChecked(j.exportDigest ~= false)
    mb.btnGen.txt:SetText(L.JOURNEY_BTN_EXPORT or "Generate Export")

    if tab == "timeline" then
        mb.timelinePanel:Show()
        mb.exportPanel:Hide()
        local tlStr = self:BuildTimelineText(40)
        mb.tlText:SetText(tlStr)
        local h = math.max(220, (mb.tlText:GetStringHeight() or 200) + 18)
        mb.tlChild:SetHeight(h)
        mb.exportHint:SetText(L.JOURNEY_TIMELINE_HINT or "Showing latest 40 adventure highlights. Type above to save a note or start a new chapter.")
    else
        mb.timelinePanel:Hide()
        mb.exportPanel:Show()
        if (mb.exportBox:GetText() or "") == "" then
            mb.exportHint:SetText(L.JOURNEY_EXPORT_HINT or "Digest mode keeps all highlights compact for Ctrl+C; full data is also saved in SavedVariables/AzerothNarrator.lua.")
        end
    end
end

function Journey:RefreshLocale()
    if self.win and self.win:IsShown() then
        self:RefreshWindow()
    end
end

function Journey:OpenWindow(autoGenerate)
    local f = self:BuildWindow()
    self.confirmClearUntil = 0
    self.activeTab = autoGenerate and "export" or (self.activeTab or "timeline")
    if self:IsRecording() then self:FlushZoneTime() end
    self:RefreshWindow()
    f:Show()
    if autoGenerate and self:GetData() and self:GetData().authorized then
        self:PopulateExportBox()
    end
end
