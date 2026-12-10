-- AzerothNarrator State: Per-character 6-state lifecycle, arc progress & /azn flag
local AN = _G.AzerothNarrator
if not AN then return end

local State = {}
AN.State = State

-- Valid node lifecycle states:
--   "unlocked" | "queued" | "playing" | "completed" | "interrupted" | "skipped"
function State:Init()
    AzerothNarratorDB = AzerothNarratorDB or {}
    AzerothNarratorCharDB = AzerothNarratorCharDB or {}
    AN.CopyDefaults(AN.DEFAULTS, AzerothNarratorDB)

    local cdb = AzerothNarratorCharDB
    cdb.nodes = cdb.nodes or {}
    cdb.arcs = cdb.arcs or {}
    -- Migrate legacy chardb.played[id] = ts if present
    if type(cdb.played) == "table" then
        for nid, ts in pairs(cdb.played) do
            if not cdb.nodes[nid] then
                cdb.nodes[nid] = { state = "completed", ts = ts, count = 1 }
            end
        end
    end

    AN.db = AzerothNarratorDB
    AN.chardb = cdb
end

function State:GetNodeState(nodeId)
    local rec = AN.chardb and AN.chardb.nodes and AN.chardb.nodes[nodeId]
    return rec and rec.state or nil
end

function State:SetNodeState(nodeId, newState, scriptId)
    if not (AN.chardb and AN.chardb.nodes) then return end
    local rec = AN.chardb.nodes[nodeId]
    if not rec then
        rec = { count = 0 }
        AN.chardb.nodes[nodeId] = rec
    end
    rec.state = newState
    rec.ts = time()
    if scriptId then rec.lastScript = scriptId end
    if newState == "completed" then
        rec.count = (rec.count or 0) + 1
    end
end

function State:IsConsumed(nodeId)
    local st = self:GetNodeState(nodeId)
    return st == "completed" or st == "skipped"
end

function State:IsCompleted(nodeId)
    return self:GetNodeState(nodeId) == "completed"
end

function State:TouchArc(arcId, chapterId)
    if not arcId or arcId == "" or not AN.chardb then return end
    AN.chardb.arcs[arcId] = {
        chapter = chapterId or "",
        lastTs = time(),
    }
end

function State:GetArcIdleHours(arcId)
    local rec = AN.chardb and AN.chardb.arcs and AN.chardb.arcs[arcId]
    if not rec or not rec.lastTs then return 0 end
    return (time() - rec.lastTs) / 3600
end

function State:ResetCharacter()
    if not AN.chardb then return end
    wipe(AN.chardb.nodes)
    wipe(AN.chardb.arcs)
    if AN.chardb.played then wipe(AN.chardb.played) end
end

function State:Flag(item, note)
    if not AN.db then return false end
    AN.db.flags = AN.db.flags or {}
    local entry = {
        ts = date("%Y-%m-%d %H:%M:%S"),
        char = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?"),
        faction = AN.GetPlayerFaction(),
        zone = GetRealZoneText and GetRealZoneText() or "",
        subzone = GetSubZoneText and GetSubZoneText() or "",
        nodeId = item and item.nodeId or "",
        scriptId = item and item.scriptId or "",
        voicePack = item and item.voicePack or "",
        note = (note and note ~= "") and note or ((AN.L and AN.L.FLAG_DEFAULT_NOTE) or "No note"),
    }
    AN.db.flags[#AN.db.flags + 1] = entry
    return true, entry, #AN.db.flags
end
