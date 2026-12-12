-- AzerothNarrator Core: Events, resting prologue trigger, and /azn slash commands
local AN = _G.AzerothNarrator
if not AN then return end

local zonePending = false
local wasOnTaxi = false
local taxiLandingZone = nil
local taxiLandingSub = nil
local loadingHoldUntil = 0

local function CheckZone(ignoreFlight)
    zonePending = false
    if not (AN.db and AN.db.enableZone) then return end
    if not ignoreFlight and (AN.db.muteInFlight ~= false) and AN.IsInFlight() then
        if UnitOnTaxi and UnitOnTaxi("player") then
            wasOnTaxi = true
        end
        AN.Debug("当前处于飞行/航线状态，跳过途经区域触发：%s", (GetRealZoneText and GetRealZoneText()) or "")
        return
    end
    local inInstance, instType = false, "none"
    if IsInInstance then
        inInstance, instType = IsInInstance()
    end
    local zone = (GetRealZoneText and GetRealZoneText()) or ""
    if inInstance then
        taxiLandingZone, taxiLandingSub = nil, nil
        if instType == "pvp" or instType == "arena" then
            AN.Debug("战场/竞技场内跳过自动区域旁白")
            return
        end
        local instName = (GetInstanceInfo and GetInstanceInfo()) or ""
        AN.Scheduler:EnqueueList(AN.Registry:GetTriggers("dungeon_intro", instName) or AN.Registry:GetTriggers("dungeon_intro", zone))
        return
    end
    local sub = (GetSubZoneText and GetSubZoneText()) or ""
    if not ignoreFlight and (AN.db.muteInFlight ~= false) and taxiLandingZone then
        if zone == taxiLandingZone and sub == taxiLandingSub then
            AN.Debug("航线落点静默：仍停留在落脚点 %s / %s，走出后再开讲", zone, sub)
            return
        end
        -- Player walked/rode out of the flight landing subzone into the open world
        taxiLandingZone, taxiLandingSub = nil, nil
    end
    if sub ~= "" and AN.STARTING_VALLEY_SUBZONES and AN.STARTING_VALLEY_SUBZONES[sub] then
        -- Inside an enclosed Lv 1-5 racial starting valley: play ONLY the starting subzone story,
        -- deferring the grand parent zone_enter intro until the player actually steps out of the valley!
        local starterKey = (AN.STARTING_SUBZONE_ALIAS and AN.STARTING_SUBZONE_ALIAS[sub]) or sub
        AN.Debug("出生点新手谷检查：%s（映射=%s），暂缓父级大区 %s", sub, starterKey, zone)
        AN.Scheduler:EnqueueList(AN.Registry:GetTriggers("subzone_enter", starterKey))
        return
    end
    AN.Debug("区域检查：%s / %s", zone, sub)
    AN.Scheduler:EnqueueList(AN.Registry:GetTriggers("zone_enter", zone))
    if sub ~= "" then
        AN.Scheduler:EnqueueList(AN.Registry:GetTriggers("subzone_enter", sub))
    end
end

local function AppendEligibleNodes(out, seen, list, pf)
    if not list then return end
    for _, nid in ipairs(list) do
        if not seen[nid] then
            local node = AN.Registry:GetNode(nid)
            if node and (not node.faction or node.faction == "common" or node.faction == pf) then
                if AN.Registry:ResolveScript(nid, pf) then
                    seen[nid] = true
                    out[#out + 1] = nid
                end
            end
        end
    end
end

function AN.TriggerCurrentZoneManual()
    local pf = AN.GetPlayerFaction()
    local inInstance = IsInInstance and IsInInstance()
    local zone = (GetRealZoneText and GetRealZoneText()) or ""
    local sub = (GetSubZoneText and GetSubZoneText()) or ""
    local candidates, seen = {}, {}

    if inInstance then
        local instName = (GetInstanceInfo and GetInstanceInfo()) or ""
        AppendEligibleNodes(candidates, seen, AN.Registry:GetTriggers("dungeon_intro", instName), pf)
        if #candidates == 0 then
            AppendEligibleNodes(candidates, seen, AN.Registry:GetTriggers("dungeon_intro", zone), pf)
        end
    elseif sub ~= "" and AN.STARTING_VALLEY_SUBZONES and AN.STARTING_VALLEY_SUBZONES[sub] then
        local starterKey = (AN.STARTING_SUBZONE_ALIAS and AN.STARTING_SUBZONE_ALIAS[sub]) or sub
        AppendEligibleNodes(candidates, seen, AN.Registry:GetTriggers("subzone_enter", starterKey), pf)
        AppendEligibleNodes(candidates, seen, AN.Registry:GetTriggers("zone_enter", zone), pf)
    else
        AppendEligibleNodes(candidates, seen, AN.Registry:GetTriggers("zone_enter", zone), pf)
        if sub ~= "" then
            AppendEligibleNodes(candidates, seen, AN.Registry:GetTriggers("subzone_enter", sub), pf)
        end
    end

    if #candidates == 0 then
        local L = AN.L or {}
        local label = (sub ~= "" and sub ~= zone) and (zone .. " / " .. sub) or (zone ~= "" and zone or "?")
        AN.Print(L.HERE_NONE_FMT or "No narration available for current area (%s).", label)
        return false
    end

    AN.Scheduler:EnqueueManualBatch(candidates)
    return true
end

local function ScheduleZoneCheck(delay, ignoreFlight)
    if zonePending and not ignoreFlight then return end
    zonePending = true
    C_Timer.After(delay or (AN.db and AN.db.zoneDebounce) or 1.5, function()
        CheckZone(ignoreFlight)
    end)
end

local f = CreateFrame("Frame")
AN.eventFrame = f

f:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        local name = ...
        if name ~= AN.ADDON_NAME then return end
        AN.State:Init()
        if AN.RefreshLocale then AN.RefreshLocale() end
        AN.UI:Init(AN.db)
        if AN.Journey and AN.Journey.Init then
            AN.Journey:Init()
        end
        if AN.CameraDirector and AN.CameraDirector.Init then
            AN.CameraDirector:Init()
        end
        C_Timer.After(0.5, function()
            if AN.RefreshLocale then AN.RefreshLocale() end
            local nCount = AN.Registry:CountNodes()
            local vPacks = AN.Registry:ListVoicePacks()
            local L = AN.L or {}
            AN.Print(L.READY_FMT or "v%s ready: %d nodes, %d voice pack(s) (faction: %s, locale: %s).",
                AN.VERSION, nCount, #vPacks, AN.GetPlayerFaction(), AN.GetEffectiveLocale())
        end)
    elseif event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin, isReloadingUi = ...
        local isZoneTransfer = (not isInitialLogin and not isReloadingUi)
        local inInstance, instType = false, "none"
        if IsInInstance then
            inInstance, instType = IsInInstance()
        end
        local settle = (AN.db and AN.db.loadingSettleDelay) or 4.0

        -- Clear any prior flight-master landing quiet state on loading screen
        taxiLandingZone, taxiLandingSub = nil, nil

        if isZoneTransfer then
            -- Hearthstone / portal / boat / dungeon loading screen: immediately prune stale old-zone narrations
            AN.Scheduler:PruneStaleQueue(true)
        end

        if inInstance then
            if instType == "pvp" or instType == "arena" then
                return
            end
            local dungeonDelay = math.max(4.5, settle)
            loadingHoldUntil = GetTime() + dungeonDelay - 0.1
            AN.Debug("进入地下城/团队副本，%.1f 秒后检测副本开场叙事", dungeonDelay)
            ScheduleZoneCheck(dungeonDelay)
            return
        end

        local inStart = AN.Scheduler:IsInStartingArea()
        local hasPrologue = AN.Registry:GetNode("sys_welcome_prologue") and not AN.State:IsConsumed("sys_welcome_prologue")
        local grace = (AN.db and AN.db.cinematicGrace) or 4.0

        if inStart then
            -- Racial starting area: wait for Blizzard intro cinematic + grace, play welcome FIRST,
            -- and delay zone/subzone narration by a generous window so player isn't spammed on spawn!
            local startZoneDelay = (AN.db and AN.db.startingZoneDelay) or 30
            loadingHoldUntil = GetTime() + grace
            if hasPrologue then
                AN.Scheduler:TryWelcomePrologue(grace)
                ScheduleZoneCheck(grace + startZoneDelay)
            else
                ScheduleZoneCheck(startZoneDelay)
            end
        elseif isZoneTransfer then
            -- Hearthstone / portal / continent transfer: calm settle window before zone narration
            loadingHoldUntil = GetTime() + settle - 0.1
            AN.Debug("切图/传送/炉石落地，%.1f 秒后平稳检测新区域叙事", settle)
            ScheduleZoneCheck(settle)
        else
            loadingHoldUntil = GetTime() + 3.0
            if hasPrologue and IsResting and IsResting() then
                AN.Scheduler:TryWelcomePrologue(2.5)
                ScheduleZoneCheck(8.0)
            else
                ScheduleZoneCheck(3.5)
            end
        end
    elseif event == "CINEMATIC_START" or event == "PLAY_MOVIE" then
        AN.Scheduler:OnCinematicStart()
    elseif event == "CINEMATIC_STOP" or event == "STOP_MOVIE" then
        AN.Scheduler:OnCinematicStop()
    elseif event == "PLAYER_UPDATE_RESTING" then
        if IsResting and IsResting() then
            AN.Scheduler:TryWelcomePrologue(2.0)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if AN.CameraDirector and AN.CameraDirector.OnCombatStart then
            AN.CameraDirector:OnCombatStart()
        end
        AN.Scheduler:OnCombatStart()
    elseif event == "PLAYER_REGEN_ENABLED" then
        AN.Scheduler:OnCombatEnd()
        if AN.Player and AN.Player.bgSoundPrev ~= nil and not AN.Player:IsPlaying() then
            AN.Player:ReleaseBgSound(false)
        end
    elseif event == "PLAYER_CONTROL_LOST" then
        -- Detect boarding a flight path (UnitOnTaxi may flip on the next frame)
        C_Timer.After(0.3, function()
            if UnitOnTaxi and UnitOnTaxi("player") then
                wasOnTaxi = true
                AN.Debug("检测到起飞航线，途经区域将静默跳过")
            end
        end)
    elseif event == "PLAYER_CONTROL_GAINED" then
        if wasOnTaxi then
            wasOnTaxi = false
            if AN.db and AN.db.muteInFlight ~= false then
                -- Landing quiet mode: do NOT auto-play right at the flight master;
                -- wait until the player actually rides/walks out of the landing subzone!
                taxiLandingZone = (GetRealZoneText and GetRealZoneText()) or ""
                taxiLandingSub = (GetSubZoneText and GetSubZoneText()) or ""
                AN.Debug("航线已落地于 %s / %s（落地不急播，离开落脚子区后开讲）", taxiLandingZone, taxiLandingSub)
            else
                ScheduleZoneCheck(2.0)
            end
            C_Timer.After(1.5, function() AN.Scheduler:Pump() end)
        end
    elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" then
        if GetTime() < loadingHoldUntil then
            AN.Debug("切图缓冲期内忽略抖动事件：%s", event)
            return
        end
        ScheduleZoneCheck()
    elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" then
        AN.Scheduler:OnDialogClosed()
    elseif event == "PLAYER_UNGHOST" or event == "PLAYER_ALIVE" then
        AN.Scheduler:OnPlayerResurrected()
    elseif event == "QUEST_ACCEPTED" then
        -- Fallback trigger for first-run prologue if player never entered an inn yet
        AN.Scheduler:TryWelcomePrologue(0.5)
        if not (AN.db and AN.db.enableQuest) then return end
        local a, b = ...
        local questID = (type(b) == "number" and b > 0) and b or a
        C_Timer.After((AN.db and AN.db.acceptDelay) or 1.5, function()
            AN.Scheduler:EnqueueList(AN.Registry:GetTriggers("quest_accept", questID))
        end)
    elseif event == "QUEST_TURNED_IN" then
        if not (AN.db and AN.db.enableQuest) then return end
        local questID = ...
        C_Timer.After(1.0, function()
            AN.Scheduler:EnqueueList(AN.Registry:GetTriggers("quest_complete", questID))
        end)
    elseif event == "ITEM_TEXT_READY" then
        if not (AN.db and AN.db.enabled) then return end
        local rawTitle = ItemTextGetItem and ItemTextGetItem()
        if issecretvalue and issecretvalue(rawTitle) then rawTitle = nil end
        local bookTitle = (type(rawTitle) == "string") and rawTitle or ""
        local zone = (GetRealZoneText and GetRealZoneText()) or ""
        local sub = (GetSubZoneText and GetSubZoneText()) or ""
        local btLow, zLow, sLow = bookTitle:lower(), zone:lower(), sub:lower()
        local isUtherBook = (
            bookTitle:find("光明使者乌瑟尔", 1, true)
            or btLow:find("uther the lightbringer", 1, true)
            or ((sub:find("乌瑟尔", 1, true) or sLow:find("uther", 1, true)) and (bookTitle ~= ""))
            or ((zone:find("西瘟疫", 1, true) or zLow:find("western plaguelands", 1, true))
                and (bookTitle:find("乌瑟尔", 1, true) or btLow:find("uther", 1, true)))
        )
        if isUtherBook then
            local list = AN.Registry:GetTriggers("book_read", "uthers_tomb_book")
            local nid = (list and list[1]) or "egg_uthers_tomb_silver_hand"
            local cur = AN.Player and AN.Player.current
            local now = GetTime()
            if (not cur or cur.nodeId ~= nid) and (now - (AN._lastEggTs or 0) > 10) then
                AN._lastEggTs = now
                AN.Debug("彩蛋触发（乌瑟尔之墓翻书）：%s (%s)", nid, bookTitle)
                AN.Scheduler:Enqueue(nid, true)
            end
        end
    elseif event == "CHAT_MSG_SAY" or event == "CHAT_MSG_YELL"
        or event == "CHAT_MSG_GUILD" or event == "CHAT_MSG_OFFICER"
        or event == "CHAT_MSG_PARTY" or event == "CHAT_MSG_PARTY_LEADER"
        or event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER"
        or event == "CHAT_MSG_INSTANCE_CHAT" or event == "CHAT_MSG_INSTANCE_CHAT_LEADER"
        or event == "CHAT_MSG_CHANNEL" or event == "CHAT_MSG_WHISPER_INFORM" then
        if not (AN.db and AN.db.enabled) then return end
        local rawMsg, rawSender = ...
        local rawGuid = select(12, ...)
        if issecretvalue and (issecretvalue(rawMsg) or issecretvalue(rawSender) or issecretvalue(rawGuid)) then
            return
        end
        if type(rawMsg) ~= "string" or rawMsg == "" then return end
        local isSelf = (event == "CHAT_MSG_WHISPER_INFORM")
        if not isSelf then
            local myGuid = UnitGUID and UnitGUID("player")
            if type(rawGuid) == "string" and type(myGuid) == "string" and rawGuid == myGuid then
                isSelf = true
            elseif type(rawSender) == "string" and UnitName then
                local myName = UnitName("player")
                local shortSender = rawSender:match("^([^%-]+)") or rawSender
                if myName and shortSender == myName then isSelf = true end
            end
        end
        if not isSelf then return end

        local msgLow = rawMsg:lower()
        local matched = {}
        if rawMsg:find("北域", 1, true) or msgLow:find("beiyu", 1, true) then
            matched[#matched + 1] = "egg_guild_beiyu"
        end
        if rawMsg:find("浮生半卷", 1, true) or msgLow:find("fusheng", 1, true) then
            matched[#matched + 1] = "egg_guild_fusheng"
        end
        for _, nid in ipairs(matched) do
            if not AN.State:IsConsumed(nid) then
                AN.Debug("彩蛋触发（玩家聊天关键字）：%s", nid)
                AN.Scheduler:Enqueue(nid, false)
            end
        end
    elseif event == "PLAYER_LOGOUT" then
        if AN.CameraDirector and AN.CameraDirector.RestoreImmediate then
            AN.CameraDirector:RestoreImmediate()
        end
        if AN.Player and AN.Player.ReleaseBgSound then
            AN.Player:ReleaseBgSound(true)
        end
    elseif event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
        local addonName, blockedFunc = ...
        if addonName == AN.ADDON_NAME then
            local msg = string.format("%s: %s", tostring(event), tostring(blockedFunc))
            if AN.db then
                AN.db.lastBlockedAction = date("%Y-%m-%d %H:%M:%S") .. " | " .. msg
            end
            AN.Print("|cffff6644[诊断] 检测到受限调用 -> %s|r", msg)
        end
    elseif event == "VOICE_CHAT_TTS_PLAYBACK_STARTED"
        or event == "VOICE_CHAT_TTS_PLAYBACK_FINISHED"
        or event == "VOICE_CHAT_TTS_PLAYBACK_FAILED" then
        AN.Player:OnTTSEvent(event)
    end
end)

for _, e in ipairs({
    "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_UPDATE_RESTING",
    "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED",
    "CINEMATIC_START", "CINEMATIC_STOP", "PLAY_MOVIE", "STOP_MOVIE",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_UNGHOST", "PLAYER_ALIVE",
    "GOSSIP_CLOSED", "QUEST_FINISHED",
    "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
    "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA",
    "QUEST_ACCEPTED", "QUEST_TURNED_IN", "ITEM_TEXT_READY",
    "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_CHANNEL", "CHAT_MSG_WHISPER_INFORM",
    "VOICE_CHAT_TTS_PLAYBACK_STARTED", "VOICE_CHAT_TTS_PLAYBACK_FINISHED", "VOICE_CHAT_TTS_PLAYBACK_FAILED",
}) do
    pcall(f.RegisterEvent, f, e)
end

------------------------------------------------------------------------
-- Slash Commands (/azn, /叙事)
------------------------------------------------------------------------
local function OnOff(arg, cur)
    if arg == "on" then return true elseif arg == "off" then return false end
    return not cur
end

local function OnOffText(val)
    local L = AN.L or {}
    return val and (L.ON or "ON") or (L.OFF or "OFF")
end

SLASH_AZEROTHNARRATOR1 = "/azn"
SLASH_AZEROTHNARRATOR2 = "/叙事"
SlashCmdList.AZEROTHNARRATOR = function(msg)
    local L = AN.L or {}
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()

    if cmd == "" or cmd == "help" then
        for _, line in ipairs(L.HELP or {}) do AN.Print(line) end
    elseif cmd == "welcome" then
        AN.Scheduler:Enqueue("sys_welcome_prologue", true)
    elseif cmd == "test" then
        AN.Scheduler:Enqueue("wf_zone_enter_westfall", true)
    elseif cmd == "skip" then
        AN.Scheduler:Skip()
    elseif cmd == "stop" then
        AN.Scheduler:Stop(true)
        AN.Print(L.STOPPED_MSG or "Stopped.")
    elseif cmd == "replay" then
        AN.Scheduler:Replay()
    elseif cmd == "play" then
        if not AN.Scheduler:Enqueue(arg, true) then
            AN.Print(L.NOT_FOUND_FMT or "Node not found: %s", arg)
        end
    elseif cmd == "flag" then
        local item = AN.Player:GetCurrentOrLast()
        local ok, entry, total = AN.State:Flag(item, arg)
        if ok then
            AN.Print(L.FLAG_CMD_OK or "Logged flag #%d: [%s] %s", total, entry.nodeId ~= "" and entry.nodeId or (L.NONE or "none"), entry.note)
        end
    elseif cmd == "locale" or cmd == "lang" then
        local map = { zhcn = "zhCN", cn = "zhCN", zh = "zhCN", enus = "enUS", en = "enUS", auto = "auto" }
        local chosen = map[(arg or ""):lower()]
        if chosen then
            AN.db.preferredLocale = chosen
            local eff = AN.GetEffectiveLocale()
            local prefVP = AN.db.preferredVoicePack
            if prefVP and prefVP ~= "auto" then
                local vp = AN.Registry.voicePacks[prefVP]
                if vp and vp.meta and vp.meta.locale and vp.meta.locale ~= eff then
                    AN.db.preferredVoicePack = "auto"
                end
            end
            if AN.RefreshLocale then AN.RefreshLocale() end
            L = AN.L or {}
        end
        AN.Print(L.LOCALE_FMT or "Locale: %s (effective: %s)", tostring(AN.db.preferredLocale or "auto"), AN.GetEffectiveLocale())
    elseif cmd == "voicepack" or cmd == "vp" then
        if arg == "" then
            local packs = AN.Registry:ListVoicePacks()
            AN.Print(L.VP_HEADER_FMT or "Preferred voice pack: %s (%d)", tostring(AN.db.preferredVoicePack), #packs)
            for _, p in ipairs(packs) do
                local dname = (L.VP_NAMES and L.VP_NAMES[p.packId]) or p.displayName
                AN.Print(L.VP_ITEM_FMT or "  • %s | %s | %d | %s",
                    p.packId, dname, p.count, table.concat(p.volumes, ", "))
            end
        else
            AN.db.preferredVoicePack = arg
            if arg == "auto" then
                AN.db.preferredLocale = "auto"
            else
                local vp = AN.Registry.voicePacks[arg]
                if vp and vp.meta and vp.meta.locale then
                    AN.db.preferredLocale = vp.meta.locale
                end
            end
            if AN.RefreshLocale then AN.RefreshLocale() end
            L = AN.L or {}
            local dname = (L.VP_NAMES and L.VP_NAMES[arg]) or arg
            AN.Print(L.VP_SET_FMT or "Switched preferred voice pack to: %s", dname)
        end
    elseif cmd == "combat" then
        if arg == "defer" or arg == "pause" or arg == "ignore" then
            AN.db.combatMode = arg
        end
        AN.Print(L.COMBAT_FMT or "Combat mode: %s", AN.db.combatMode)
    elseif cmd == "mode" then
        if arg == "auto" or arg == "tts" or arg == "audio" then AN.db.mode = arg end
        AN.Print(L.MODE_FMT or "Mode: %s", AN.db.mode)
    elseif cmd == "channel" then
        local map = { dialog = "Dialog", master = "Master", sfx = "SFX" }
        local chosen = map[(arg or ""):lower()]
        if chosen then AN.db.soundChannel = chosen end
        AN.Print(L.CHANNEL_FMT or "Sound channel: %s", AN.db.soundChannel or "Dialog")
    elseif cmd == "here" then
        AN.TriggerCurrentZoneManual()
    elseif cmd == "journey" or cmd == "book" or cmd == "log" then
        if not AN.Journey then return end
        local subCmd = (arg or ""):lower()
        if subCmd == "on" then
            AN.Journey:SetEnabled(true)
        elseif subCmd == "off" then
            AN.Journey:SetEnabled(false)
        elseif subCmd == "export" then
            AN.Journey:OpenWindow(true)
        else
            AN.Journey:OpenWindow(false)
        end
    elseif cmd == "export" then
        if AN.Journey then AN.Journey:OpenWindow(true) end
    elseif cmd == "note" or cmd == "memo" then
        if AN.Journey then AN.Journey:AddMemo(arg) end
    elseif cmd == "chapter" or cmd == "ch" then
        if AN.Journey then AN.Journey:AddChapter(arg) end
    elseif cmd == "persona" or cmd == "motto" then
        if AN.Journey then AN.Journey:SetBookTagline(arg) end
    elseif cmd == "enable" or cmd == "toggle" then
        AN.db.enabled = OnOff(arg, AN.db.enabled ~= false)
        if AN.UI and AN.UI.UpdateMinimapState then AN.UI:UpdateMinimapState() end
        AN.Print(L.ENABLE_FMT or "Auto narration: %s", OnOffText(AN.db.enabled))
    elseif cmd == "flight" then
        AN.db.muteInFlight = OnOff(arg, AN.db.muteInFlight ~= false)
        AN.Print(L.FLIGHT_FMT or "Mute in flight: %s", OnOffText(AN.db.muteInFlight))
    elseif cmd == "dialog" or cmd == "npc" then
        AN.db.pauseInDialog = OnOff(arg, AN.db.pauseInDialog ~= false)
        AN.Print(L.DIALOG_FMT or "Pause in dialog: %s", OnOffText(AN.db.pauseInDialog))
        if not AN.db.pauseInDialog then
            AN.Scheduler:Pump()
        end
    elseif cmd == "bg" or cmd == "background" then
        AN.db.keepBgSound = OnOff(arg, AN.db.keepBgSound ~= false)
        if AN.db.keepBgSound then
            if AN.Player and AN.Player:IsPlaying() then AN.Player:AcquireBgSound() end
        else
            if AN.Player and AN.Player.ReleaseBgSound then AN.Player:ReleaseBgSound(true) end
        end
        AN.Print(L.BG_FMT or "Keep audio on Alt-Tab: %s", OnOffText(AN.db.keepBgSound))
    elseif cmd == "list" then
        local ids = {}
        for id in pairs(AN.Registry.nodes) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local n = AN.Registry.nodes[id]
            local st = AN.State:GetNodeState(id) or "·"
            local sc = AN.Registry:ResolveScript(id, AN.GetPlayerFaction())
            local mark = st == "completed" and "|cff55ff55✓|r" or (st == "skipped" and "|cffffaa44»|r" or "|cff888888·|r")
            AN.Print("%s %s |cff999999[%s/%s]|r %s", mark, id, n.dim or "?", n.faction or "common", sc and sc.title or "?")
        end
    elseif cmd == "sub" then AN.db.subtitles = OnOff(arg, AN.db.subtitles); AN.Print(L.SUB_FMT or "Subtitles: %s", OnOffText(AN.db.subtitles))
    elseif cmd == "once" then AN.db.onlyOnce = OnOff(arg, AN.db.onlyOnce); AN.Print(L.ONCE_FMT or "Play once: %s", OnOffText(AN.db.onlyOnce))
    elseif cmd == "zone" then AN.db.enableZone = OnOff(arg, AN.db.enableZone); AN.Print(L.ZONE_FMT or "Zone narration: %s", OnOffText(AN.db.enableZone))
    elseif cmd == "quest" then AN.db.enableQuest = OnOff(arg, AN.db.enableQuest); AN.Print(L.QUEST_FMT or "Quest narration: %s", OnOffText(AN.db.enableQuest))
    elseif cmd == "reset" then AN.State:ResetCharacter(); AN.Print(L.RESET_MSG or "Cleared.")
    elseif cmd == "show" then AN.UI:Show(true)
    elseif cmd == "hide" then AN.UI:Hide()
    elseif cmd == "resetpos" or cmd == "pos" then
        AN.UI:ResetPosition()
        AN.Print((AN.UI_LOCALE == "enUS") and "Subtitle bar reset to default position above chat." or "说书框已重置到文字频道上方默认位置。")
    elseif cmd == "minimap" or cmd == "mm" then
        AN.db.minimap = AN.db.minimap or { hide = false, angle = 150, icon = "chronicle" }
        AN.db.minimap.hide = not OnOff(arg, not AN.db.minimap.hide)
        if AN.UI.UpdateMinimapVisibility then AN.UI:UpdateMinimapVisibility() end
        AN.Print(L.MINIMAP_FMT or "Minimap button: %s", OnOffText(not AN.db.minimap.hide))
    elseif cmd == "icon" then
        if arg == "" then
            local cur = (AN.db.minimap and AN.db.minimap.icon) or "chronicle"
            local parts = {}
            for i, p in ipairs(AN.UI.MINIMAP_ICON_PRESETS or {}) do
                local name = (AN.UI_LOCALE == "enUS") and p.en or p.zh
                local mark = (p.id == cur) and "*" or ""
                parts[#parts + 1] = string.format("%d.%s%s", i, name, mark)
            end
            AN.Print((AN.UI_LOCALE == "enUS")
                and ("Minimap icon (/azn icon 1-" .. #(AN.UI.MINIMAP_ICON_PRESETS or {}) .. "): " .. table.concat(parts, " | "))
                or ("小地图图标（/azn icon 1~" .. #(AN.UI.MINIMAP_ICON_PRESETS or {}) .. " 实时切换）：" .. table.concat(parts, " | ")))
        else
            local preset = AN.UI:SetMinimapIcon(arg)
            local name = (AN.UI_LOCALE == "enUS") and preset.en or preset.zh
            AN.Print((AN.UI_LOCALE == "enUS")
                and ("Switched minimap icon to: " .. name)
                or ("已切换小地图图标为：" .. name))
        end
    elseif cmd == "debug" then AN.db.debug = not AN.db.debug; AN.Print(L.DEBUG_FMT or "Debug: %s", OnOffText(AN.db.debug))
    elseif cmd == "camtest" then
        if AN.CameraProbe and AN.CameraProbe.Run then
            AN.CameraProbe:Run(arg)
        end
    elseif cmd == "cam" or cmd == "camdemo" then
        if AN.CameraDirector and AN.CameraDirector.HandleCommand then
            AN.CameraDirector:HandleCommand(cmd == "camdemo" and "demo" or arg)
        end
    elseif cmd == "status" then
        local cur = AN.Player.current
        local packs = AN.Registry:ListVoicePacks()
        AN.Print(L.STATUS_1_FMT or "v%s | locale=%s | mode=%s | pack=%s(%d) | faction=%s | combat=%s | flightMute=%s | queue=%d | current=%s",
            AN.VERSION, AN.GetEffectiveLocale(), AN.db.mode, tostring(AN.db.preferredVoicePack), #packs,
            AN.GetPlayerFaction(), AN.db.combatMode, OnOffText(AN.db.muteInFlight ~= false),
            #AN.Scheduler.queue, cur and cur.nodeId or (L.NONE or "none"))
        AN.Print(L.STATUS_2_FMT or "Stats: audio=%d | nativeTTS(start=%d/done=%d/fail=%d/err=%d) | flags=%d",
            AN.Player.stats.audioPlayed, AN.Player.stats.ttsStarted, AN.Player.stats.ttsFinished,
            AN.Player.stats.ttsFailed, AN.Player.stats.speakErrors, #(AN.db.flags or {}))
    else
        AN.Print(L.UNKNOWN_CMD_FMT or "Unknown command: %s", cmd)
    end
end
