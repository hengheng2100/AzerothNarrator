-- AzerothNarrator Scheduler: Priority arbitration, faction filter, leave-zone pruning & combat deferral
local AN = _G.AzerothNarrator
if not AN then return end

local Scheduler = {
    queue = {}, -- array of { nodeId, scriptId, arcId, chapterId, title, text, priority, force, validZones, triggerType }
    inCinematic = false,
    holdUntil = 0, -- GetTime() timestamp until which automatic playback waits (breathing gap)
    dialogCloseToken = 0,
    combatEndToken = 0,
}
AN.Scheduler = Scheduler

local function UI(method, ...)
    if AN.UI and AN.UI[method] then AN.UI[method](AN.UI, ...) end
end

local function IsInCombat()
    return InCombatLockdown and InCombatLockdown()
end

local function IsDeadOrGhostNow()
    return UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
end

local function IsInNpcDialogNow()
    if not (AN.db and AN.db.pauseInDialog ~= false) then return false end
    if QuestFrame and QuestFrame.IsShown and QuestFrame:IsShown() then return true end
    if GossipFrame and GossipFrame.IsShown and GossipFrame:IsShown() then return true end
    return false
end

local function IsInCinematicNow()
    if Scheduler.inCinematic then return true end
    if InCinematic and InCinematic() then return true end
    if MovieFrame and MovieFrame.IsShown and MovieFrame:IsShown() then return true end
    return false
end

function Scheduler:IsInStartingArea()
    local sub = (GetSubZoneText and GetSubZoneText()) or ""
    if AN.STARTING_VALLEY_SUBZONES and AN.STARTING_VALLEY_SUBZONES[sub] then return true end
    if UnitLevel and (UnitLevel("player") or 2) <= 1 then return true end
    return false
end

function Scheduler:HoldAuto(seconds)
    local untilTs = GetTime() + (seconds or 0)
    if untilTs > self.holdUntil then
        self.holdUntil = untilTs
    end
    C_Timer.After((seconds or 0) + 0.2, function()
        self:Pump()
    end)
end

local function IsZoneStillValid(validZones, validZoneIds)
    local hasNames = validZones and #validZones > 0
    local hasIds = validZoneIds and #validZoneIds > 0
    if not hasNames and not hasIds then return true end
    local realZone = (GetRealZoneText and GetRealZoneText()) or ""
    local instName = (IsInInstance and IsInInstance() and GetInstanceInfo and GetInstanceInfo()) or ""
    if hasNames then
        for _, z in ipairs(validZones) do
            if z == realZone or (instName ~= "" and z == instName) then
                return true
            end
        end
    end
    if hasIds and C_Map and C_Map.GetAreaInfo then
        for _, aid in ipairs(validZoneIds) do
            local ok, locName = pcall(C_Map.GetAreaInfo, aid)
            if ok and locName and locName ~= "" and (locName == realZone or (instName ~= "" and locName == instName)) then
                return true
            end
        end
    end
    return false
end

local function IsDimensionEnabled(dim)
    local db = AN.db
    if not db then return true end
    if dim == "system" then return true end
    if dim == "zone" or dim == "subzone" or dim == "dungeon" then return db.enableZone end
    if dim == "quest" then return db.enableQuest end
    if dim == "arc_chapter" or dim == "arc_recap" then return db.enableArc end
    if dim == "world" then return db.enableWorld end
    return true
end

function Scheduler:GetPriority(node, isManual)
    local pmap = (AN.db and AN.db.priorities) or AN.DEFAULTS.priorities
    if isManual then return pmap.manual or 100 end
    if node.prio and node.prio > 0 then return node.prio end
    return pmap[node.t] or 50
end

function Scheduler:CanEnqueue(nodeId, force)
    local node = AN.Registry:GetNode(nodeId)
    if not node then return false, "节点不存在" end
    if force then return true, node end

    if not (AN.db and AN.db.enabled) then return false, "插件已禁用" end
    if not IsDimensionEnabled(node.dim) then return false, "该叙事维度已关闭" end

    -- Faction scope check
    local pf = AN.GetPlayerFaction()
    if node.faction and node.faction ~= "common" and node.faction ~= pf then
        return false, "非当前阵营剧情(" .. node.faction .. ")"
    end

    -- Lifecycle check
    if AN.db.onlyOnce and AN.State:IsConsumed(nodeId) then
        return false, "已收听或跳过"
    end

    -- Deduplicate active / queued
    if AN.Player.current and AN.Player.current.nodeId == nodeId then
        return false, "正在播放"
    end
    for _, q in ipairs(self.queue) do
        if q.nodeId == nodeId then return false, "已在队列" end
    end

    -- Prereq quests
    if node.pre then
        for _, qid in ipairs(node.pre) do
            if not AN.IsQuestDone(qid) then
                return false, "前置任务未完成 #" .. tostring(qid)
            end
        end
    end
    -- Prereq played nodes
    if node.prePlayed then
        for _, pid in ipairs(node.prePlayed) do
            if not AN.State:IsCompleted(pid) then
                return false, "前置旁白未完成 " .. tostring(pid)
            end
        end
    end

    return true, node
end

function Scheduler:Enqueue(nodeId, force, noInterrupt)
    -- Guarantee welcome prologue ALWAYS precedes the character's very first automatic narration
    if not force and nodeId ~= "sys_welcome_prologue"
        and AN.Registry:GetNode("sys_welcome_prologue")
        and not AN.State:IsConsumed("sys_welcome_prologue") then
        local alreadyQueued = (AN.Player.current and AN.Player.current.nodeId == "sys_welcome_prologue")
        if not alreadyQueued then
            for _, q in ipairs(self.queue) do
                if q.nodeId == "sys_welcome_prologue" then alreadyQueued = true; break end
            end
        end
        if not alreadyQueued then
            self:Enqueue("sys_welcome_prologue", false)
        end
    end

    local ok, nodeOrWhy = self:CanEnqueue(nodeId, force)
    if not ok then
        AN.Debug("跳过 %s：%s", tostring(nodeId), tostring(nodeOrWhy))
        return false
    end
    local node = nodeOrWhy
    local sc = AN.Registry:ResolveScript(nodeId, AN.GetPlayerFaction())
    if not sc then
        AN.Debug("跳过 %s：未匹配当前阵营/语言脚本", tostring(nodeId))
        return false
    end

    local prio = self:GetPriority(node, force)
    if force and noInterrupt then
        prio = math.max(1, prio - 1)
    end
    local item = {
        nodeId = nodeId,
        scriptId = sc.id,
        locale = sc.locale or "zhCN",
        arcId = node.arc or "",
        chapterId = node.chapter or "",
        title = sc.title or nodeId,
        text = sc.text or "",
        priority = prio,
        force = force and true or false,
        validZones = node.validZones,
        validZoneIds = node.validZoneIds,
        triggerType = node.t,
    }

    -- Deduplicate if manually re-queuing an item already sitting in the queue
    if force then
        for i = #self.queue, 1, -1 do
            if self.queue[i].nodeId == nodeId then
                table.remove(self.queue, i)
            end
        end
    else
        -- 1. Subzone anti-pileup: riding fast across subzones replaces older unplayed subzone_enter
        if item.triggerType == "subzone_enter" then
            for i = #self.queue, 1, -1 do
                local ex = self.queue[i]
                if not ex.force and ex.triggerType == "subzone_enter" then
                    AN.Debug("子区防堆积：新子区 %s 替换未播旧子区 %s", item.nodeId, ex.nodeId)
                    AN.State:SetNodeState(ex.nodeId, "unlocked", ex.scriptId)
                    table.remove(self.queue, i)
                end
            end
        end
        -- 2. Same-arc burst coalescing: avoid duplicate same-type quest narrations from the same arc piling up
        if item.arcId ~= "" and (item.triggerType == "quest_accept" or item.triggerType == "quest_complete") then
            for i = #self.queue, 1, -1 do
                local ex = self.queue[i]
                if not ex.force and ex.arcId == item.arcId and ex.triggerType == item.triggerType then
                    AN.Debug("同故事线合并：以新节点 %s 替代未播节点 %s", item.nodeId, ex.nodeId)
                    AN.State:SetNodeState(ex.nodeId, "unlocked", ex.scriptId)
                    table.remove(self.queue, i)
                end
            end
        end
    end

    -- Insert sorted by priority descending (FIFO among equal priority)
    local inserted = false
    for i, existing in ipairs(self.queue) do
        if item.priority > existing.priority then
            table.insert(self.queue, i, item)
            inserted = true
            break
        end
    end
    if not inserted then
        self.queue[#self.queue + 1] = item
    end

    if not force then
        AN.State:SetNodeState(nodeId, "queued", sc.id)
        -- 3. Automatic queue cap: prevent hub quest-bursts from stacking minutes of backlog
        local maxAuto = (AN.db and AN.db.maxAutoQueue) or 2
        if maxAuto > 0 then
            local function isProtected(it)
                return it.force or it.triggerType == "first_rest" or it.triggerType == "dungeon_intro"
            end
            local autoCount = 0
            for _, q in ipairs(self.queue) do
                if not isProtected(q) then autoCount = autoCount + 1 end
            end
            while autoCount > maxAuto do
                local dropIdx = nil
                for i = #self.queue, 1, -1 do
                    local q = self.queue[i]
                    if not isProtected(q) then
                        if not dropIdx or q.priority < self.queue[dropIdx].priority then
                            dropIdx = i
                        end
                    end
                end
                if not dropIdx then break end
                local dropped = table.remove(self.queue, dropIdx)
                AN.State:SetNodeState(dropped.nodeId, "unlocked", dropped.scriptId)
                AN.Debug("自动队列上限(%d)：暂缓释放 %s（保留为未消耗状态）", maxAuto, dropped.nodeId)
                autoCount = autoCount - 1
            end
        end
    end
    UI("OnQueueChanged", #self.queue)

    -- Manual play interrupts current immediately (unless part of a multi-item manual batch)
    if force and not noInterrupt and AN.Player:IsPlaying() then
        AN.Player:Stop("interrupted", true)
    end
    self:Pump()
    return true
end

function Scheduler:EnqueueManualBatch(list)
    if not list or #list == 0 then return 0 end
    local queued = 0
    for _, nid in ipairs(list) do
        if self:Enqueue(nid, true, queued > 0) then
            queued = queued + 1
        end
    end
    return queued
end

function Scheduler:EnqueueList(list, force)
    if not list then return end
    for _, nid in ipairs(list) do
        self:Enqueue(nid, force)
    end
end

function Scheduler:Pump()
    if AN.Player:IsPlaying() then return end
    if #self.queue == 0 then
        UI("OnIdle", 0)
        return
    end

    local head = self.queue[1]

    -- Never play automatic narration over Blizzard's intro cinematic / cutscene
    if IsInCinematicNow() and not head.force then
        AN.Debug("开场动画/过场进行中，挂起队列首项：%s", head.nodeId)
        UI("OnIdle", #self.queue)
        return
    end

    -- Respect post-prologue / starting-zone breathing gap for automatic items
    if not head.force and GetTime() < self.holdUntil then
        AN.Debug("留白缓冲中（剩余 %.1fs），暂缓播放：%s", self.holdUntil - GetTime(), head.nodeId)
        UI("OnIdle", #self.queue)
        return
    end

    -- Suppress automatic zone/subzone narrations while riding a flight path or flying
    if not head.force and (AN.db and AN.db.muteInFlight ~= false) and AN.IsInFlight()
        and (head.triggerType == "zone_enter" or head.triggerType == "subzone_enter") then
        AN.Debug("飞行中，暂缓区域旁白：%s", head.nodeId)
        UI("OnIdle", #self.queue)
        return
    end

    -- Suppress automatic narrations while dead or running back as a ghost
    if IsDeadOrGhostNow() and not head.force then
        AN.Debug("角色处于死亡/灵魂状态，暂缓自动旁白：%s", head.nodeId)
        UI("OnIdle", #self.queue)
        return
    end

    -- Hold new automatic narrations while player is talking to an NPC or reading quest text
    if IsInNpcDialogNow() and not head.force then
        AN.Debug("正在与 NPC 对话/阅读任务面板，暂缓开讲：%s", head.nodeId)
        UI("OnIdle", #self.queue)
        return
    end

    -- Combat deferral for automatic queued items
    local combatMode = (AN.db and AN.db.combatMode) or "defer"
    if IsInCombat() and combatMode ~= "ignore" and not head.force then
        AN.Debug("战斗中，队列首项 %s 延后至脱战播放", head.nodeId)
        UI("OnIdle", #self.queue)
        return
    end

    -- Pop next valid item (pre-play revalidation: prune stale leave-zone items!)
    while #self.queue > 0 do
        local item = table.remove(self.queue, 1)
        if not item.force and not IsZoneStillValid(item.validZones, item.validZoneIds) then
            AN.Debug("播前重验淘汰已离区条目：%s", item.nodeId)
            AN.State:SetNodeState(item.nodeId, "unlocked", item.scriptId)
        else
            AN.State:SetNodeState(item.nodeId, "playing", item.scriptId)
            AN.State:TouchArc(item.arcId, item.chapterId)
            AN.Debug("开播 [%d] %s (%s)", item.priority, item.nodeId, item.title)
            AN.Player:Start(item, #self.queue)
            return
        end
    end

    UI("OnIdle", 0)
end

function Scheduler:OnTrackFinished(cur, finalState)
    if cur and cur.nodeId then
        AN.State:SetNodeState(cur.nodeId, finalState or "completed", cur.scriptId)
    end
    UI("OnQueueChanged", #self.queue)

    -- Leave a comfortable breathing gap after welcome prologue before any starting-zone/area narration
    if cur and cur.nodeId == "sys_welcome_prologue" and finalState == "completed" then
        local gap = self:IsInStartingArea()
            and ((AN.db and AN.db.startingZoneDelay) or 30)
            or ((AN.db and AN.db.postPrologueGap) or 15)
        AN.Debug("序幕播放完毕，留出 %.0f 秒呼吸间隔后再播区域旁白", gap)
        UI("OnIdle", #self.queue)
        self:HoldAuto(gap)
        return
    end

    -- Natural breathing gap between consecutive automatic narrations (avoid wall-to-wall chatter)
    if finalState == "completed" and #self.queue > 0 and not self.queue[1].force then
        local nextT = self.queue[1].triggerType
        local gap = (nextT == "zone_enter" or nextT == "subzone_enter") and 12 or 4
        UI("OnIdle", #self.queue)
        self:HoldAuto(gap)
        return
    end

    self:Pump()
end

function Scheduler:OnCinematicStart()
    self.inCinematic = true
    AN.Debug("检测到游戏开场动画/过场，暂停自动旁白")
    if AN.Player:IsPlaying() and AN.Player.current then
        local cur = AN.Player.current
        local node = AN.Registry:GetNode(cur.nodeId)
        table.insert(self.queue, 1, {
            nodeId = cur.nodeId,
            scriptId = cur.scriptId,
            locale = cur.locale,
            arcId = cur.arcId,
            chapterId = cur.chapterId,
            title = cur.title,
            text = cur.text,
            priority = self:GetPriority(node or { t = "first_rest" }, false),
            force = false,
            validZones = node and node.validZones,
            validZoneIds = node and node.validZoneIds,
            triggerType = node and node.t,
        })
        AN.Player:Stop("interrupted", true)
        UI("OnIdle", #self.queue)
    end
end

function Scheduler:OnCinematicStop()
    self.inCinematic = false
    local grace = (AN.db and AN.db.cinematicGrace) or 4.0
    AN.Debug("游戏开场动画结束，%.1f 秒后恢复叙事调度", grace)
    self:HoldAuto(grace)
end

function Scheduler:PruneStaleQueue(stopInvalidCurrent)
    local removed = 0
    for i = #self.queue, 1, -1 do
        local it = self.queue[i]
        if not it.force and not IsZoneStillValid(it.validZones, it.validZoneIds) then
            AN.Debug("切图清理旧区域待播条目：%s", it.nodeId)
            AN.State:SetNodeState(it.nodeId, "unlocked", it.scriptId)
            table.remove(self.queue, i)
            removed = removed + 1
        end
    end
    if removed > 0 then
        UI("OnQueueChanged", #self.queue)
    end

    if stopInvalidCurrent and AN.Player:IsPlaying() and AN.Player.current then
        local cur = AN.Player.current
        local node = AN.Registry:GetNode(cur.nodeId)
        if node and not IsZoneStillValid(node.validZones, node.validZoneIds) then
            local elapsed = cur.startedAt and (GetTime() - cur.startedAt) or 0
            local dur = (cur.duration and cur.duration > 0) and cur.duration or 1
            local state = (elapsed / dur >= 0.75) and "completed" or "unlocked"
            AN.Debug("切图至新区域，优雅结束旧区域旁白：%s（状态=%s）", cur.nodeId, state)
            AN.State:SetNodeState(cur.nodeId, state, cur.scriptId)
            AN.Player:Stop("interrupted", true)
            UI("OnIdle", #self.queue)
        end
    end
end

function Scheduler:OnDialogClosed()
    if #self.queue == 0 or AN.Player:IsPlaying() then return end
    self.dialogCloseToken = self.dialogCloseToken + 1
    local my = self.dialogCloseToken
    local delay = (AN.db and AN.db.postDialogDelay) or 1.2
    C_Timer.After(delay, function()
        if my == self.dialogCloseToken and not IsInNpcDialogNow() and not AN.Player:IsPlaying() then
            self:Pump()
        end
    end)
end

function Scheduler:OnPlayerResurrected()
    if #self.queue == 0 or AN.Player:IsPlaying() then return end
    C_Timer.After(2.5, function()
        if not IsDeadOrGhostNow() and not IsInCombat() and not IsInNpcDialogNow() and not AN.Player:IsPlaying() then
            self:Pump()
        end
    end)
end

function Scheduler:Skip()
    -- Manual skip cuts through any breathing gap so the next queued tale starts crisply
    self.holdUntil = 0
    if AN.Player:IsPlaying() then
        AN.Player:Stop("skipped", false)
    else
        self:Pump()
    end
end

function Scheduler:Stop(clearQueue)
    self.holdUntil = 0
    if clearQueue then
        for _, it in ipairs(self.queue) do
            AN.State:SetNodeState(it.nodeId, "unlocked", it.scriptId)
        end
        wipe(self.queue)
    end
    if AN.Player:IsPlaying() then
        AN.Player:Stop("interrupted", true)
    end
    UI("OnIdle", #self.queue)
end

function Scheduler:Replay()
    local cur = AN.Player:GetCurrentOrLast()
    if not cur or not cur.nodeId then
        AN.Print((AN.L and AN.L.NO_HISTORY) or "No narration has been played yet.")
        return
    end
    if AN.Journey and AN.Journey.OnStoryReplayed then
        AN.Journey:OnStoryReplayed(cur.nodeId, cur.title)
    end
    self:Enqueue(cur.nodeId, true)
end

function Scheduler:OnCombatStart()
    local mode = (AN.db and AN.db.combatMode) or "defer"
    if mode == "pause" and AN.Player:IsPlaying() then
        local cur = AN.Player.current
        if cur then
            local elapsed = cur.startedAt and (GetTime() - cur.startedAt) or 0
            local dur = (cur.duration and cur.duration > 0) and cur.duration or 1
            local ratio = elapsed / dur
            if ratio >= 0.75 then
                -- Already heard 75%+: mark completed instead of forcing a full 0:00 replay after combat
                AN.Debug("进入战斗（pause 模式），当前旁白已播 %.0f%%，直接记为听完不再重播：%s", ratio * 100, cur.nodeId)
                AN.State:SetNodeState(cur.nodeId, "completed", cur.scriptId)
                AN.Player:Stop("completed", true)
                UI("OnIdle", #self.queue)
                return
            end
            AN.Debug("进入战斗（pause 模式），暂停并放回队列待脱战续播：%s", cur.nodeId)
            local alreadyInQueue = false
            for _, q in ipairs(self.queue) do
                if q.nodeId == cur.nodeId then alreadyInQueue = true; break end
            end
            if not alreadyInQueue then
                local node = AN.Registry:GetNode(cur.nodeId)
                table.insert(self.queue, 1, {
                    nodeId = cur.nodeId,
                    scriptId = cur.scriptId,
                    locale = cur.locale,
                    arcId = cur.arcId,
                    chapterId = cur.chapterId,
                    title = cur.title,
                    text = cur.text,
                    priority = self:GetPriority(node or { t = "quest_accept" }, false),
                    force = false,
                    validZones = node and node.validZones,
                    validZoneIds = node and node.validZoneIds,
                    triggerType = node and node.t,
                })
            end
            AN.Player:Stop("interrupted", true)
            UI("OnIdle", #self.queue)
        end
    end
end

function Scheduler:OnCombatEnd()
    if #self.queue > 0 and not AN.Player:IsPlaying() then
        self.combatEndToken = self.combatEndToken + 1
        local my = self.combatEndToken
        local delay = (AN.db and AN.db.combatResumeDelay) or 2.2
        C_Timer.After(delay, function()
            if my == self.combatEndToken and not IsInCombat() and not IsDeadOrGhostNow() and not IsInNpcDialogNow() then
                self:Pump()
            end
        end)
    end
end

function Scheduler:TryWelcomePrologue(delay)
    if not AN.Registry:GetNode("sys_welcome_prologue") then return end
    if AN.State:IsConsumed("sys_welcome_prologue") then return end
    C_Timer.After(delay or 2.0, function()
        if not IsInCombat() and not AN.State:IsConsumed("sys_welcome_prologue") then
            self:Enqueue("sys_welcome_prologue", false)
        end
    end)
end
