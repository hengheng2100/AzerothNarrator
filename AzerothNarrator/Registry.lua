-- AzerothNarrator Registry: Pluggable LorePack & VoicePack registration
local AN = _G.AzerothNarrator
if not AN then return end

local Registry = {
    lorePacks = {},   -- list of meta
    nodes = {},       -- [nodeId] = nodeTable
    scripts = {},     -- [scriptId] = scriptTable
    nodeScripts = {}, -- [nodeId] = { scriptId, ... }
    triggers = {},    -- [triggerType][triggerKey] = { nodeId, ... }
    voicePacks = {},  -- [packId] = { meta = ..., volumes = { [vol]=true }, audio = { [scriptId]={file, dur} }, count = n }
    voiceOrder = {},  -- list of packIds in registration order
}
AN.Registry = Registry

local function AppendUnique(list, val)
    for _, v in ipairs(list) do
        if v == val then return end
    end
    list[#list + 1] = val
end

local AREA_ID_BUCKET_MAP = {
    zone_enter_id = "zone_enter",
    subzone_enter_id = "subzone_enter",
    dungeon_intro_id = "dungeon_intro",
}

local function ResolveAreaName(areaId)
    if C_Map and C_Map.GetAreaInfo and type(areaId) == "number" then
        local ok, name = pcall(C_Map.GetAreaInfo, areaId)
        if ok and name and name ~= "" then
            return name
        end
    end
    return nil
end

function AN:RegisterLorePack(meta, nodes, scripts, triggers)
    Registry.lorePacks[#Registry.lorePacks + 1] = meta or { packId = "unknown" }

    if nodes then
        for nid, node in pairs(nodes) do
            node.id = nid
            Registry.nodes[nid] = node
        end
    end

    if scripts then
        for sid, sc in pairs(scripts) do
            sc.id = sid
            Registry.scripts[sid] = sc
            local nid = sc.node
            if nid then
                Registry.nodeScripts[nid] = Registry.nodeScripts[nid] or {}
                AppendUnique(Registry.nodeScripts[nid], sid)
            end
        end
    end

    if triggers then
        for ttype, bucket in pairs(triggers) do
            local targetType = AREA_ID_BUCKET_MAP[ttype]
            if targetType then
                -- Resolve numeric WoW areaIDs via C_Map.GetAreaInfo() to exact current-client localized zone names
                Registry.triggers[targetType] = Registry.triggers[targetType] or {}
                for areaId, nlist in pairs(bucket) do
                    local locName = ResolveAreaName(areaId)
                    if locName then
                        Registry.triggers[targetType][locName] = Registry.triggers[targetType][locName] or {}
                        for _, nid in ipairs(nlist) do
                            AppendUnique(Registry.triggers[targetType][locName], nid)
                        end
                    end
                end
            else
                Registry.triggers[ttype] = Registry.triggers[ttype] or {}
                for k, nlist in pairs(bucket) do
                    Registry.triggers[ttype][k] = Registry.triggers[ttype][k] or {}
                    for _, nid in ipairs(nlist) do
                        AppendUnique(Registry.triggers[ttype][k], nid)
                    end
                end
            end
        end
    end
end

function AN:RegisterVoicePack(meta, audioMap)
    if not meta or not meta.packId then return end
    local pid = meta.packId
    local pack = Registry.voicePacks[pid]
    if not pack then
        pack = {
            meta = meta,
            volumes = {},
            audio = {},
            count = 0,
        }
        Registry.voicePacks[pid] = pack
        Registry.voiceOrder[#Registry.voiceOrder + 1] = pid
    end
    if meta.volume then
        pack.volumes[meta.volume] = true
    end
    if audioMap then
        for sid, entry in pairs(audioMap) do
            if not pack.audio[sid] then
                pack.count = pack.count + 1
            end
            pack.audio[sid] = entry
        end
    end
end

function Registry:GetNode(nodeId)
    return self.nodes[nodeId]
end

function Registry:GetTriggers(triggerType, key)
    local bucket = self.triggers[triggerType]
    return bucket and bucket[key]
end

-- Resolve best NarrationScript for a node based on locale, player faction, and style
function Registry:ResolveScript(nodeId, playerFaction)
    local sids = self.nodeScripts[nodeId]
    if not sids or #sids == 0 then return nil end

    local prefLocale = (AN.GetEffectiveLocale and AN.GetEffectiveLocale()) or (AN.db and AN.db.preferredLocale) or "zhCN"
    local prefStyle = (AN.db and AN.db.preferredStyle) or "tavern"
    playerFaction = playerFaction or AN.GetPlayerFaction()

    local best, bestScore = nil, -1
    for _, sid in ipairs(sids) do
        local sc = self.scripts[sid]
        if sc then
            local pov = sc.pov or "common"
            -- Never select opposite-faction POV
            if pov == "common" or pov == playerFaction then
                local score = 0
                -- Locale takes top priority so enUS players prefer enUS common over zhCN faction-specific
                if (sc.locale or "zhCN") == prefLocale then score = score + 1000 end
                if pov == playerFaction and playerFaction ~= "common" then score = score + 100 end
                if pov == "common" then score = score + 50 end
                if (sc.style or "tavern") == prefStyle then score = score + 10 end
                if score > bestScore then
                    bestScore = score
                    best = sc
                end
            end
        end
    end
    return best
end

-- Resolve audio file for a scriptId from preferred VoicePack, preferring matching locale before fallback
function Registry:ResolveAudio(scriptId, scriptLocale)
    local pref = (AN.db and AN.db.preferredVoicePack) or "auto"
    if pref ~= "auto" then
        local p = self.voicePacks[pref]
        if p and p.audio[scriptId] then
            return p.audio[scriptId], pref
        end
    end
    local targetLoc = scriptLocale or (AN.GetEffectiveLocale and AN.GetEffectiveLocale())
    if targetLoc then
        for _, pid in ipairs(self.voiceOrder) do
            local p = self.voicePacks[pid]
            if p and p.meta and p.meta.locale == targetLoc and p.audio[scriptId] then
                return p.audio[scriptId], pid
            end
        end
    end
    for _, pid in ipairs(self.voiceOrder) do
        local p = self.voicePacks[pid]
        if p and p.audio[scriptId] then
            return p.audio[scriptId], pid
        end
    end
    return nil, nil
end

function Registry:CountNodes()
    local n = 0
    for _ in pairs(self.nodes) do n = n + 1 end
    return n
end

function Registry:ListVoicePacks()
    local list = {}
    for _, pid in ipairs(self.voiceOrder) do
        local p = self.voicePacks[pid]
        local vols = {}
        for v in pairs(p.volumes) do vols[#vols + 1] = v end
        table.sort(vols)
        list[#list + 1] = {
            packId = pid,
            displayName = (p.meta and p.meta.displayName) or pid,
            locale = (p.meta and p.meta.locale) or "?",
            count = p.count,
            volumes = vols,
        }
    end
    return list
end
