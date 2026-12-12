-- AzerothNarrator UI: Tavern Hearth & Gold Filigree Storyteller Card + Minimap Storybook Button
local AN = _G.AzerothNarrator
if not AN then return end

local UI = {}
AN.UI = UI

local WIDTH = 424
local hideTimerToken = 0

local CUSTOM_ICON_PATH = "Interface\\AddOns\\AzerothNarrator\\Textures\\HearthChronicle"

local CATEGORY_STYLES = {
    prologue   = { icon = "Interface\\Icons\\Spell_Fire_Fire",  key = "CAT_PROLOGUE",   r = 0.96, g = 0.68, b = 0.28 },
    easter_egg = { icon = CUSTOM_ICON_PATH,                     key = "CAT_EASTER_EGG", r = 0.98, g = 0.78, b = 0.38 },
    zone       = { icon = "Interface\\Icons\\INV_Misc_Map_01",  key = "CAT_ZONE",       r = 0.88, g = 0.74, b = 0.42 },
    subzone    = { icon = "Interface\\Icons\\INV_Misc_Map_01",  key = "CAT_SUBZONE",    r = 0.84, g = 0.72, b = 0.46 },
    quest      = { icon = "Interface\\Icons\\INV_Misc_Note_01", key = "CAT_QUEST",      r = 0.95, g = 0.80, b = 0.36 },
    dungeon    = { icon = "Interface\\Icons\\INV_Misc_Key_14",  key = "CAT_DUNGEON",    r = 0.88, g = 0.56, b = 0.38 },
    default    = { icon = CUSTOM_ICON_PATH,                     key = "CAT_CHRONICLE",  r = 0.90, g = 0.74, b = 0.40 },
}

local function ApplyCardIcon(tex, path)
    if not tex then return end
    tex:SetTexture(path)
    if path == CUSTOM_ICON_PATH then
        tex:SetTexCoord(0.02, 0.98, 0.02, 0.98)
    else
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

local function ApplyVerticalGradient(tex, tr, tg, tb, ta, br, bg, bb, ba)
    if tex.SetGradient and CreateColor then
        local ok = pcall(tex.SetGradient, tex, "VERTICAL", CreateColor(br, bg, bb, ba), CreateColor(tr, tg, tb, ta))
        if ok then return end
    end
    tex:SetColorTexture(tr, tg, tb, (ta + ba) * 0.5)
end

local function GetCategoryStyle(cur)
    if not cur then return CATEGORY_STYLES.default end
    local nid = cur.nodeId or ""
    local tt = cur.triggerType or ""
    if nid == "sys_welcome_prologue" or tt == "first_rest" then
        return CATEGORY_STYLES.prologue
    elseif tt == "book_read" or tt == "chat_keyword" or tt == "easter_egg" or nid:sub(1, 4) == "egg_" then
        return CATEGORY_STYLES.easter_egg
    elseif tt == "dungeon_intro" then
        return CATEGORY_STYLES.dungeon
    elseif tt == "zone_enter" then
        return CATEGORY_STYLES.zone
    elseif tt == "subzone_enter" then
        return CATEGORY_STYLES.subzone
    elseif tt == "quest_accept" or tt == "quest_complete" then
        return CATEGORY_STYLES.quest
    end
    return CATEGORY_STYLES.default
end

local function GetDefaultPos()
    local y = 360
    if ChatFrame1 and ChatFrame1.GetTop then
        local top = ChatFrame1:GetTop()
        if top and top > 0 then
            y = math.max(360, math.floor(top + 48))
        end
    end
    return "BOTTOMLEFT", 28, y
end

local function MakeTavernButton(parent, label, width, tooltip, onClick)
    local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetSize(width or 52, 20)
    if b.SetBackdrop then
        b:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
            tile = false, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        b:SetBackdropColor(0.14, 0.10, 0.06, 0.88)
        b:SetBackdropBorderColor(0.66, 0.50, 0.24, 0.58)
    end

    local txt = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    txt:SetPoint("CENTER", 0, 0)
    txt:SetTextColor(0.92, 0.82, 0.58)
    txt:SetText(label)
    b.txt = txt

    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:SetColorTexture(0.95, 0.76, 0.34, 0.22)

    b.tooltip = tooltip
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(0.96, 0.78, 0.38, 0.95)
        end
        self.txt:SetTextColor(1.0, 0.94, 0.76)
        if self.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.tooltip, 0.96, 0.84, 0.50, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(0.66, 0.50, 0.24, 0.58)
        end
        self.txt:SetTextColor(0.92, 0.82, 0.58)
        GameTooltip:Hide()
    end)
    return b
end

------------------------------------------------------------------------
-- Storyteller Card (Plan A: Tavern Hearth & Gold Filigree)
------------------------------------------------------------------------
function UI:Init(db)
    self.db = db
    self.fadeState = nil
    self.progressActive = false
    self.progressStart = 0
    self.progressDur = 1
    self.autoHidePending = false

    local f = CreateFrame("Frame", "AzerothNarratorFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    self.frame = f
    f:SetSize(WIDTH, 92)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        local point, _, _, x, y = frame:GetPoint()
        db.frame.point, db.frame.x, db.frame.y = point, x, y
    end)

    -- Migrate untouched legacy defaults to dynamically cleared position above ChatFrame1
    if db.frame and (
        (db.frame.point == "TOP" and db.frame.x == 0 and db.frame.y == -140)
        or (db.frame.point == "BOTTOMLEFT" and db.frame.x == 28 and db.frame.y == 265)
    ) then
        local p, x, y = GetDefaultPos()
        db.frame.point, db.frame.x, db.frame.y = p, x, y
    end
    local defP, defX, defY = GetDefaultPos()
    f:SetPoint(db.frame.point or defP, UIParent, db.frame.point or defP, db.frame.x or defX, db.frame.y or defY)

    -- Tavern oak & burnished gold border
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.06, 0.045, 0.03, 0.90)
        f:SetBackdropBorderColor(0.78, 0.60, 0.28, 0.94)
    end

    -- Warm hearthfire amber sheen across upper card
    local sheen = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    sheen:SetPoint("TOPLEFT", 5, -5)
    sheen:SetPoint("TOPRIGHT", -5, -5)
    sheen:SetHeight(42)
    sheen:SetColorTexture(1, 1, 1, 1)
    ApplyVerticalGradient(sheen, 0.36, 0.21, 0.07, 0.34, 0.06, 0.04, 0.02, 0.0)

    -- Subtle inner gold hairline frame
    local topLine = f:CreateTexture(nil, "BORDER")
    topLine:SetPoint("TOPLEFT", 6, -5)
    topLine:SetPoint("TOPRIGHT", -6, -5)
    topLine:SetHeight(1)
    topLine:SetColorTexture(0.92, 0.72, 0.34, 0.32)

    -- Left Gilded Storyteller Medallion (40x40)
    local med = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    med:SetSize(40, 40)
    med:SetPoint("TOPLEFT", 11, -11)
    if med.SetBackdrop then
        med:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 8, edgeSize = 10,
            insets = { left = 2, right = 2, top = 2, bottom = 2 },
        })
        med:SetBackdropColor(0.10, 0.07, 0.04, 1.0)
        med:SetBackdropBorderColor(0.86, 0.66, 0.30, 0.95)
    end
    local medGlow = med:CreateTexture(nil, "BACKGROUND")
    medGlow:SetPoint("TOPLEFT", -4, 4)
    medGlow:SetPoint("BOTTOMRIGHT", 4, -4)
    medGlow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    medGlow:SetBlendMode("ADD")
    medGlow:SetVertexColor(0.95, 0.68, 0.25, 0.35)
    self.medGlow = medGlow

    local icon = med:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 3, -3)
    icon:SetPoint("BOTTOMRIGHT", -3, 3)
    ApplyCardIcon(icon, CATEGORY_STYLES.default.icon)
    self.icon = icon

    local L = AN.L or {}

    -- Category eyebrow (e.g., "地区志")
    local cat = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    cat:SetPoint("TOPLEFT", med, "TOPRIGHT", 10, -1)
    cat:SetJustifyH("LEFT")
    cat:SetTextColor(0.84, 0.66, 0.34)
    cat:SetText(L.CAT_CHRONICLE or "Azeroth Chronicle")
    self.category = cat

    -- Interactive queue badge (top-right: hover to preview queued tales, left-click skip, right-click clear queue)
    local statusBtn = CreateFrame("Button", nil, f)
    statusBtn:SetSize(64, 16)
    statusBtn:SetPoint("TOPRIGHT", -10, -10)
    statusBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local status = statusBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    status:SetPoint("RIGHT", statusBtn, "RIGHT", -2, 0)
    status:SetTextColor(0.84, 0.72, 0.46)
    statusBtn:SetScript("OnEnter", function(self)
        status:SetTextColor(1.0, 0.90, 0.56)
        local q = AN.Scheduler and AN.Scheduler.queue or {}
        if #q == 0 then return end
        local locL = AN.L or {}
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(string.format(locL.QUEUE_TIP_TITLE or "Queued Tales (%d)", #q), 0.98, 0.84, 0.48)
        local maxShow = math.min(#q, 8)
        for i = 1, maxShow do
            local it = q[i]
            local st = GetCategoryStyle(it)
            local catName = locL[st.key] or "Tale"
            GameTooltip:AddLine(string.format("%d. [%s] %s", i, catName, it.title or it.nodeId), 0.94, 0.88, 0.76, true)
        end
        if #q > maxShow then
            GameTooltip:AddLine(string.format(locL.QUEUE_TIP_MORE or "...and %d more", #q - maxShow), 0.72, 0.66, 0.56)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(locL.QUEUE_TIP_HINT or "Left-Click: Skip current | Right-Click: Clear queue", 0.78, 0.72, 0.56)
        GameTooltip:Show()
    end)
    statusBtn:SetScript("OnLeave", function()
        status:SetTextColor(0.84, 0.72, 0.46)
        GameTooltip:Hide()
    end)
    statusBtn:SetScript("OnClick", function(_, button)
        GameTooltip:Hide()
        if button == "RightButton" then
            local q = AN.Scheduler and AN.Scheduler.queue
            if q and #q > 0 then
                for _, it in ipairs(q) do
                    AN.State:SetNodeState(it.nodeId, "unlocked", it.scriptId)
                end
                wipe(q)
                UI:OnQueueChanged(0)
            end
        else
            AN.Scheduler:Skip()
        end
    end)
    statusBtn:Hide()
    self.statusBtn = statusBtn
    self.status = status

    -- Story chapter title
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", cat, "BOTTOMLEFT", 0, -3)
    title:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    title:SetJustifyH("LEFT")
    title:SetTextColor(0.98, 0.84, 0.48)
    title:SetText(L.ADDON_TITLE or "AzerothNarrator")
    self.title = title

    -- Delicate golden divider between header & subtitle
    local div = f:CreateTexture(nil, "ARTWORK")
    div:SetPoint("TOPLEFT", 12, -56)
    div:SetPoint("TOPRIGHT", -12, -56)
    div:SetHeight(1)
    div:SetColorTexture(0.76, 0.58, 0.28, 0.32)
    self.divider = div

    -- Warm cream parchment subtitle text
    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    sub:SetPoint("TOPLEFT", 14, -63)
    sub:SetWidth(WIDTH - 28)
    sub:SetJustifyH("LEFT")
    sub:SetJustifyV("TOP")
    sub:SetSpacing(3)
    sub:SetTextColor(0.95, 0.90, 0.80)
    self.sub = sub

    -- Always-visible compact Tavern Gold control bar along the bottom (above progress bar)
    local btnW = (AN.UI_LOCALE == "enUS") and 56 or 48
    local bReplay = MakeTavernButton(f, L.BTN_REPLAY or "Replay", btnW, L.BTN_REPLAY_TIP or "Replay",
        function() AN.Scheduler:Replay() end)
    local bSkip = MakeTavernButton(f, L.BTN_SKIP or "Skip", btnW, L.BTN_SKIP_TIP or "Skip",
        function() AN.Scheduler:Skip() end)
    local bStop = MakeTavernButton(f, L.BTN_STOP or "Stop", btnW, L.BTN_STOP_TIP or "Stop",
        function() AN.Scheduler:Stop(true) end)
    local bFlag = MakeTavernButton(f, L.BTN_FLAG or "Flag", btnW, L.BTN_FLAG_TIP or "Flag",
        function()
            local curL = AN.L or {}
            local item = AN.Player:GetCurrentOrLast()
            local ok, entry, total = AN.State:Flag(item, curL.FLAG_BAR_NOTE or "Flagged from control bar")
            if ok then
                AN.Print(curL.FLAG_BAR_OK or "Flagged [%s] (total %d)", entry.nodeId ~= "" and entry.nodeId or (curL.NONE or "none"), total)
            end
        end)
    local bHide = MakeTavernButton(f, L.BTN_HIDE or "Hide", btnW, L.BTN_HIDE_TIP or "Hide",
        function() UI:Hide() end)

    bReplay:SetPoint("BOTTOMLEFT", 11, 11)
    bSkip:SetPoint("LEFT", bReplay, "RIGHT", 5, 0)
    bStop:SetPoint("LEFT", bSkip, "RIGHT", 5, 0)
    bFlag:SetPoint("LEFT", bStop, "RIGHT", 5, 0)
    bHide:SetPoint("BOTTOMRIGHT", -11, 11)
    self.buttons = {
        replay = bReplay,
        skip = bSkip,
        stop = bStop,
        flag = bFlag,
        hide = bHide,
    }

    -- Bottom 2px Ember-Gold Progress Bar
    local progBg = f:CreateTexture(nil, "ARTWORK")
    progBg:SetPoint("BOTTOMLEFT", 6, 5)
    progBg:SetPoint("BOTTOMRIGHT", -6, 5)
    progBg:SetHeight(2)
    progBg:SetColorTexture(0.25, 0.18, 0.10, 0.65)
    self.progBg = progBg

    local progFill = f:CreateTexture(nil, "OVERLAY")
    progFill:SetPoint("BOTTOMLEFT", 6, 5)
    progFill:SetHeight(2)
    progFill:SetWidth(1)
    progFill:SetColorTexture(0.95, 0.72, 0.28, 0.95)
    self.progFill = progFill

    local progSpark = f:CreateTexture(nil, "OVERLAY", nil, 2)
    progSpark:SetSize(8, 4)
    progSpark:SetPoint("CENTER", progFill, "RIGHT", 0, 0)
    progSpark:SetColorTexture(1.0, 0.90, 0.58, 0.85)
    self.progSpark = progSpark

    -- Lightweight OnUpdate driver: smooth fade + progress bar + subtle hearth pulse + auto-hide watchdog
    f:SetScript("OnUpdate", function(frame, elapsed)
        -- 1. Card alpha fade
        if UI.fadeState then
            local st = UI.fadeState
            st.t = st.t + elapsed
            local p = math.min(1, st.t / math.max(st.dur, 0.01))
            local a = st.from + (st.to - st.from) * p
            frame:SetAlpha(a)
            if p >= 1 then
                local hideAfter = st.hideOnDone
                UI.fadeState = nil
                if hideAfter then
                    UI.autoHidePending = false
                    frame:Hide()
                    frame:SetAlpha(1)
                end
            end
        end

        -- 2. Ember-gold progress bar & subtle hearth glow pulse
        if UI.progressActive then
            local pct = math.min(1, math.max(0.005, (GetTime() - UI.progressStart) / math.max(UI.progressDur, 0.1)))
            local maxW = WIDTH - 12
            UI.progFill:SetWidth(math.max(1, maxW * pct))
            local pulse = 0.22 + 0.16 * math.sin(GetTime() * 2.6)
            UI.medGlow:SetAlpha(pulse)
            if UI.minimapGlow then UI.minimapGlow:SetAlpha(pulse + 0.12) end
        else
            UI.medGlow:SetAlpha(0)
            if UI.minimapGlow then UI.minimapGlow:SetAlpha(0) end
        end

        -- 3. Safety watchdog: guarantee non-pinned card never stays stuck open after playback ends
        if not UI.pinned and not UI.fadeState and not UI.autoHidePending and not AN.Player:IsPlaying() then
            UI:OnIdle(#(AN.Scheduler and AN.Scheduler.queue or {}))
        end
    end)

    f:SetAlpha(0)
    f:Hide()

    self:InitMinimapButton(db)
end

function UI:FadeTo(targetAlpha, duration, hideOnDone)
    if not self.frame then return end
    if targetAlpha == 0 and hideOnDone and not self.frame:IsShown() then
        self.fadeState = nil
        self.autoHidePending = false
        return
    end
    if targetAlpha > 0 and not self.frame:IsShown() then
        self.frame:SetAlpha(0)
        self.frame:Show()
    end
    self.fadeState = {
        from = self.frame:GetAlpha() or 0,
        to = targetAlpha,
        dur = duration or 0.25,
        t = 0,
        hideOnDone = hideOnDone and true or false,
    }
end

function UI:Resize()
    if not self.frame then return end
    local showSub = self.db and self.db.subtitles and (self.sub:GetText() or "") ~= ""
    self.divider:SetShown(showSub)
    self.sub:SetShown(showSub)
    if showSub then
        local sh = math.max(self.sub:GetStringHeight() or 16, 16)
        self.frame:SetHeight(104 + sh)
    else
        self.frame:SetHeight(92)
    end
end

function UI:Show(pin)
    if not self.frame then return end
    self.pinned = pin or self.pinned
    self.autoHidePending = false
    hideTimerToken = hideTimerToken + 1
    self:FadeTo(1, 0.22, false)
end

function UI:Hide()
    if not self.frame then return end
    self.pinned = false
    self.progressActive = false
    self.autoHidePending = false
    hideTimerToken = hideTimerToken + 1
    self:FadeTo(0, 0.20, true)
end

function UI:RefreshLocale()
    if not self.frame then return end
    local L = AN.L or {}
    if self.buttons then
        local btnW = (AN.UI_LOCALE == "enUS") and 56 or 48
        local spec = {
            { btn = self.buttons.replay, lbl = L.BTN_REPLAY or "Replay", tip = L.BTN_REPLAY_TIP or "Replay" },
            { btn = self.buttons.skip,   lbl = L.BTN_SKIP or "Skip",     tip = L.BTN_SKIP_TIP or "Skip" },
            { btn = self.buttons.stop,   lbl = L.BTN_STOP or "Stop",     tip = L.BTN_STOP_TIP or "Stop" },
            { btn = self.buttons.flag,   lbl = L.BTN_FLAG or "Flag",     tip = L.BTN_FLAG_TIP or "Flag" },
            { btn = self.buttons.hide,   lbl = L.BTN_HIDE or "Hide",     tip = L.BTN_HIDE_TIP or "Hide" },
        }
        for _, s in ipairs(spec) do
            if s.btn then
                s.btn:SetWidth(btnW)
                s.btn.txt:SetText(s.lbl)
                s.btn.tooltip = s.tip
            end
        end
    end

    local cur = AN.Player and AN.Player.current
    if cur then
        local style = GetCategoryStyle(cur)
        self.category:SetText(L[style.key] or "Azeroth Chronicle")
    elseif self.pinned then
        local last = AN.Player and AN.Player:GetCurrentOrLast()
        if last then
            local style = GetCategoryStyle(last)
            self.category:SetText(L[style.key] or "Azeroth Chronicle")
        else
            self.category:SetText(L.CAT_CHRONICLE or "Azeroth Chronicle")
            self.title:SetText(L.ADDON_TITLE or "AzerothNarrator")
            self.sub:SetText(L.IDLE_TEXT or "(Idle)")
            self:Resize()
        end
    else
        self.category:SetText(L.CAT_CHRONICLE or "Azeroth Chronicle")
        self.title:SetText(L.ADDON_TITLE or "AzerothNarrator")
    end

    self:OnQueueChanged(#(AN.Scheduler and AN.Scheduler.queue or {}))
    self:RefreshQuickMenu()
end

function UI:ResetPosition()
    if not self.frame or not self.db then return end
    local p, x, y = GetDefaultPos()
    self.db.frame = { point = p, x = x, y = y }
    self.frame:ClearAllPoints()
    self.frame:SetPoint(p, UIParent, p, x, y)
end

function UI:OnStart(cur, queued, duration)
    if not self.frame then return end
    -- Entering active playback transitions the card out of idle-pinned mode so it auto-hides cleanly when done
    self.pinned = false
    self.autoHidePending = false
    local L = AN.L or {}
    local style = GetCategoryStyle(cur)
    ApplyCardIcon(self.icon, style.icon)
    self.category:SetText(L[style.key] or "Azeroth Chronicle")
    self.category:SetTextColor(style.r, style.g, style.b)
    self.title:SetText(cur.title or cur.nodeId)
    self:OnQueueChanged(queued or 0)
    self.sub:SetText("")

    self.progressActive = true
    self.progressStart = GetTime()
    self.progressDur = (duration and duration > 0) and duration or 15
    self.progFill:SetWidth(1)
    self.progBg:Show()
    self.progFill:Show()
    self.progSpark:Show()

    self:Show(false)
    self:Resize()
end

function UI:OnSegment(cur, text)
    if not self.frame then return end
    if self.db and self.db.subtitles then
        self.sub:SetText(text or "")
    end
    self:Resize()
end

function UI:OnQueueChanged(queued)
    local L = AN.L or {}
    if self.status and self.statusBtn then
        if queued and queued > 0 then
            self.status:SetText(string.format(L.QUEUE_FMT or "Queue +%d", queued))
            local w = math.max(54, math.ceil((self.status:GetStringWidth() or 46) + 8))
            self.statusBtn:SetWidth(w)
            self.statusBtn:Show()
        else
            self.status:SetText("")
            self.statusBtn:Hide()
            if GameTooltip and GameTooltip:IsOwned(self.statusBtn) then
                GameTooltip:Hide()
            end
        end
    end
end

function UI:OnIdle(queued)
    if not self.frame then return end
    self.progressActive = false
    self.progFill:SetWidth(WIDTH - 12)
    self.progSpark:Hide()
    if self.minimapGlow then self.minimapGlow:SetAlpha(0) end
    self:OnQueueChanged(queued or 0)

    if self.pinned then
        local L = AN.L or {}
        ApplyCardIcon(self.icon, CATEGORY_STYLES.default.icon)
        self.category:SetText(L.CAT_CHRONICLE or "Azeroth Chronicle")
        self.title:SetText(L.ADDON_TITLE or "AzerothNarrator")
        self.sub:SetText(L.IDLE_TEXT or "(Idle)")
        self:Resize()
        return
    end

    if not self.frame:IsShown() then
        self.autoHidePending = false
        return
    end
    -- Idempotent: if already fading out or hide countdown is active, do NOT postpone hiding
    if (self.fadeState and self.fadeState.to == 0) or self.autoHidePending then
        return
    end

    self.autoHidePending = true
    hideTimerToken = hideTimerToken + 1
    local my = hideTimerToken
    local delay = (self.db and self.db.uiAutoHideDelay) or 0.8
    C_Timer.After(delay, function()
        if my == hideTimerToken then
            UI.autoHidePending = false
            if not AN.Player:IsPlaying() and not UI.pinned then
                UI:FadeTo(0, 0.35, true)
            end
        end
    end)
end

------------------------------------------------------------------------
-- Minimap Storybook Button & Tavern Quick Menu (Zero-Taint Custom Frame)
------------------------------------------------------------------------
local function PositionMinimapButton(btn, angleDeg)
    local rad = math.rad(angleDeg or 150)
    local w = (Minimap and Minimap.GetWidth and Minimap:GetWidth()) or 190
    local r = (w * 0.5) + 5
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

function UI:UpdateMinimapVisibility()
    if not self.minimapBtn then return end
    local hidden = self.db and self.db.minimap and self.db.minimap.hide
    self.minimapBtn:SetShown(not hidden)
    self:UpdateMinimapState()
end

local MINIMAP_ICON_PRESETS = {
    { id = "chronicle", path = CUSTOM_ICON_PATH,                              zh = "烛光故事集（专属）", en = "Candlelit Chronicle" },
    { id = "lantern",   path = "Interface\\Icons\\INV_Misc_Lantern_01",       zh = "旅人暖光提灯",       en = "Traveler's Lantern" },
    { id = "box",       path = "Interface\\Icons\\INV_Misc_OrnateBox",        zh = "鎏金秘宝匣",         en = "Gilded Story Box" },
    { id = "mug",       path = "Interface\\Icons\\INV_Drink_05",              zh = "酒馆麦酒杯",         en = "Tavern Ale Mug" },
    { id = "watch",     path = "Interface\\Icons\\INV_Misc_PocketWatch_01",   zh = "古铜时光怀表",       en = "Chronicle Pocketwatch" },
    { id = "letter",    path = "Interface\\Icons\\INV_Letter_15",             zh = "火漆蜡封信",         en = "Wax-Sealed Letter" },
    { id = "flute",     path = "Interface\\Icons\\INV_Misc_Flute_02",         zh = "吟游诗人之笛",       en = "Bard's Flute" },
    { id = "hearth",    path = "Interface\\Icons\\Spell_Fire_Fire",           zh = "酒馆暖炉火",         en = "Tavern Hearthfire" },
}
UI.MINIMAP_ICON_PRESETS = MINIMAP_ICON_PRESETS

local function ResolveMinimapIcon(choice)
    local idx = tonumber(choice)
    if idx and MINIMAP_ICON_PRESETS[idx] then
        return MINIMAP_ICON_PRESETS[idx]
    end
    local key = type(choice) == "string" and choice:lower() or ""
    for _, p in ipairs(MINIMAP_ICON_PRESETS) do
        if p.id == key then return p end
    end
    return MINIMAP_ICON_PRESETS[1]
end

local function ApplyMinimapIconTexture(tex, path)
    if not tex then return end
    if path == CUSTOM_ICON_PATH then
        tex:SetTexture(path)
        tex:SetTexCoord(0.02, 0.98, 0.02, 0.98)
    elseif SetPortraitToTexture then
        tex:SetTexCoord(0, 1, 0, 1)
        SetPortraitToTexture(tex, path)
    else
        tex:SetTexture(path)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

function UI:SetMinimapIcon(choice)
    local preset = ResolveMinimapIcon(choice)
    if self.db then
        self.db.minimap = self.db.minimap or { hide = false, angle = 150 }
        self.db.minimap.icon = preset.id
    end
    ApplyMinimapIconTexture(self.minimapIcon, preset.path)
    self:UpdateMinimapState()
    return preset
end

function UI:UpdateMinimapState()
    if not self.minimapIcon then return end
    local enabled = not (self.db and self.db.enabled == false)
    if self.minimapIcon.SetDesaturated then
        self.minimapIcon:SetDesaturated(not enabled)
    end
    self.minimapIcon:SetAlpha(enabled and 1.0 or 0.55)
end

local function ShortVoicePackName(packId, packs)
    local L = AN.L or {}
    if not packId or packId == "" or packId == "auto" then
        return L.VP_AUTO or "Auto"
    end
    if L.VP_NAMES and L.VP_NAMES[packId] then
        return L.VP_NAMES[packId]
    end
    for _, p in ipairs(packs or {}) do
        if p.packId == packId then
            local name = p.displayName or packId
            -- Trim parenthetical subtitle for compact menu fit
            name = name:gsub("（[^）]*）", ""):gsub("%([^%)]*%)", ""):gsub("%s+$", "")
            if AN.UI_LOCALE == "enUS" and name:find("[\128-\255]") then
                return packId
            end
            return name ~= "" and name or packId
        end
    end
    return packId
end

function UI:BuildQuickMenu()
    if self.menu then return self.menu end
    local m = CreateFrame("Frame", "AzerothNarratorMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    m:SetSize(236, 320)
    m:SetFrameStrata("DIALOG")
    m:SetClampedToScreen(true)
    if m.SetBackdrop then
        m:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        m:SetBackdropColor(0.07, 0.05, 0.035, 0.95)
        m:SetBackdropBorderColor(0.80, 0.62, 0.30, 0.95)
    end
    tinsert(UISpecialFrames, "AzerothNarratorMenu")

    local hdr = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdr:SetPoint("TOPLEFT", 12, -10)
    hdr:SetTextColor(0.98, 0.84, 0.48)
    m.header = hdr

    local sep1 = m:CreateTexture(nil, "ARTWORK")
    sep1:SetPoint("TOPLEFT", 10, -27)
    sep1:SetPoint("TOPRIGHT", -10, -27)
    sep1:SetHeight(1)
    sep1:SetColorTexture(0.76, 0.58, 0.28, 0.35)

    m.rows = {}
    for i = 1, 18 do
        local row = CreateFrame("Button", nil, m)
        row:SetHeight(20)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(0.90, 0.70, 0.30, 0.20)
        local txt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        txt:SetPoint("LEFT", 6, 0)
        txt:SetPoint("RIGHT", -6, 0)
        txt:SetJustifyH("LEFT")
        txt:SetWordWrap(false)
        txt:SetTextColor(0.94, 0.88, 0.76)
        row.txt = txt
        m.rows[i] = row
    end

    m.seps = {}
    for i = 1, 4 do
        local sep = m:CreateTexture(nil, "ARTWORK")
        sep:SetHeight(1)
        sep:SetColorTexture(0.76, 0.58, 0.28, 0.25)
        sep:Hide()
        m.seps[i] = sep
    end

    m:Hide()
    self.menu = m
    return m
end

function UI:ToggleQuickMenu(anchorBtn)
    local m = self:BuildQuickMenu()
    if m:IsShown() then
        m:Hide()
        return
    end
    local L = AN.L or {}
    local db = self.db or {}
    local onOffPlain = function(v) return v and (L.ON or "ON") or (L.OFF or "OFF") end
    local onOffColor = function(v)
        return v and ("|cff6ee07a" .. (L.ON or "ON") .. "|r") or ("|cffd86c5c" .. (L.OFF or "OFF") .. "|r")
    end
    local combatLabel = function(mode)
        if mode == "pause" then return L.COMBAT_PAUSE or "Pause"
        elseif mode == "ignore" then return L.COMBAT_IGNORE or "Ignore"
        else return L.COMBAT_DEFER or "Defer" end
    end
    local localeLabel = function(pref)
        if not pref or pref == "" or pref == "auto" then return L.LOCALE_AUTO or "Auto" end
        if pref == "zhCN" then return L.LOCALE_ZH or "zhCN" end
        if pref == "enUS" then return L.LOCALE_EN or "enUS" end
        return pref
    end

    local packs = AN.Registry:ListVoicePacks()
    local vpShort = ShortVoicePackName(db.preferredVoicePack, packs)

    m.header:SetText(L.MENU_TITLE or "AzerothNarrator")

    local gold = "|cffe6b34d·|r "
    local items = {
        { label = gold .. (L.MENU_REPLAY or "Replay Last"), fn = function() AN.Scheduler:Replay(); m:Hide() end },
        { label = gold .. (L.MENU_HERE or "Tell Current Zone"), fn = function() AN.TriggerCurrentZoneManual(); m:Hide() end },
        { label = gold .. (L.MENU_SKIP or "Skip Current"), fn = function() AN.Scheduler:Skip(); m:Hide() end },
        { label = gold .. (L.MENU_STOP or "Stop & Clear"), fn = function() AN.Scheduler:Stop(true); m:Hide() end },
        { divider = true },
        { label = string.format(L.MENU_ENABLED or "Auto Narration: %s", onOffColor(db.enabled ~= false)),
          fn = function()
              db.enabled = not (db.enabled ~= false)
              UI:UpdateMinimapState()
              AN.Print(L.ENABLE_FMT or "Auto narration: %s", onOffPlain(db.enabled))
              UI:RefreshQuickMenu()
          end },
        { label = string.format(L.MENU_COMBAT or "Combat Mode: %s", "|cffe6c87a" .. combatLabel(db.combatMode) .. "|r"),
          fn = function()
              local order = { defer = "pause", pause = "ignore", ignore = "defer" }
              db.combatMode = order[db.combatMode or "defer"] or "defer"
              AN.Print(L.COMBAT_FMT or "Combat mode: %s", db.combatMode)
              UI:RefreshQuickMenu()
          end },
        { label = string.format(L.MENU_SUB or "Subtitles: %s", onOffColor(db.subtitles)),
          fn = function() db.subtitles = not db.subtitles; AN.Print(L.SUB_FMT or "Subtitles: %s", onOffPlain(db.subtitles)); UI:RefreshQuickMenu() end },
        { label = string.format(L.MENU_FLIGHT or "Mute in Flight: %s", onOffColor(db.muteInFlight ~= false)),
          fn = function() db.muteInFlight = not (db.muteInFlight ~= false); AN.Print(L.FLIGHT_FMT or "Mute in flight: %s", onOffPlain(db.muteInFlight)); UI:RefreshQuickMenu() end },
        { label = string.format(L.MENU_DIALOG or "Pause in Dialog: %s", onOffColor(db.pauseInDialog ~= false)),
          fn = function()
              db.pauseInDialog = not (db.pauseInDialog ~= false)
              AN.Print(L.DIALOG_FMT or "Pause in dialog: %s", onOffPlain(db.pauseInDialog))
              if not db.pauseInDialog then AN.Scheduler:Pump() end
              UI:RefreshQuickMenu()
          end },
        { label = string.format(L.MENU_BG or "Keep Audio on Alt-Tab: %s", onOffColor(db.keepBgSound ~= false)),
          fn = function()
              db.keepBgSound = not (db.keepBgSound ~= false)
              if db.keepBgSound then
                  if AN.Player and AN.Player:IsPlaying() then AN.Player:AcquireBgSound() end
              else
                  if AN.Player and AN.Player.ReleaseBgSound then AN.Player:ReleaseBgSound(true) end
              end
              AN.Print(L.BG_FMT or "Keep audio on Alt-Tab: %s", onOffPlain(db.keepBgSound))
              UI:RefreshQuickMenu()
          end },
        { label = string.format(L.MENU_CHANNEL or "Channel: %s", "|cffe6c87a" .. (db.soundChannel or "Dialog") .. "|r"),
          fn = function()
              local order = { Dialog = "Master", Master = "SFX", SFX = "Dialog" }
              db.soundChannel = order[db.soundChannel or "Dialog"] or "Dialog"
              AN.Print(L.CHANNEL_FMT or "Channel: %s", db.soundChannel)
              UI:RefreshQuickMenu()
          end },
        { label = string.format(L.MENU_LOCALE or "Locale: %s", "|cffe6c87a" .. localeLabel(db.preferredLocale) .. "|r"),
          fn = function()
              local order = { auto = "zhCN", zhCN = "enUS", enUS = "auto" }
              db.preferredLocale = order[db.preferredLocale or "auto"] or "auto"
              local eff = AN.GetEffectiveLocale()
              local prefVP = db.preferredVoicePack
              if prefVP and prefVP ~= "auto" then
                  local vp = AN.Registry.voicePacks[prefVP]
                  if vp and vp.meta and vp.meta.locale and vp.meta.locale ~= eff then
                      db.preferredVoicePack = "auto"
                  end
              end
              if AN.RefreshLocale then AN.RefreshLocale() end
              local newL = AN.L or {}
              AN.Print(newL.LOCALE_FMT or "Locale: %s (%s)", db.preferredLocale, eff)
          end },
        { label = string.format(L.MENU_VOICEPACK or "Voice Pack: %s", "|cffe6c87a" .. vpShort .. "|r"),
          fn = function()
              local curPacks = AN.Registry:ListVoicePacks()
              local cycle = { "auto" }
              for _, p in ipairs(curPacks) do cycle[#cycle + 1] = p.packId end
              local cur = db.preferredVoicePack or "auto"
              local nextIdx = 1
              for i, pid in ipairs(cycle) do
                  if pid == cur then nextIdx = (i % #cycle) + 1; break end
              end
              local chosen = cycle[nextIdx] or "auto"
              db.preferredVoicePack = chosen
              if chosen == "auto" then
                  db.preferredLocale = "auto"
              else
                  local vp = AN.Registry.voicePacks[chosen]
                  if vp and vp.meta and vp.meta.locale then
                      db.preferredLocale = vp.meta.locale
                  end
              end
              if AN.RefreshLocale then AN.RefreshLocale() end
              local newL = AN.L or {}
              AN.Print(newL.VP_SET_FMT or "Switched preferred voice pack to: %s", ShortVoicePackName(chosen, curPacks))
          end },
        { divider = true },
        { label = (function()
              local j = AN.Journey and AN.Journey:GetData()
              local stTxt
              if not j or not j.authorized then
                  stTxt = "|cff999999" .. (L.JOURNEY_MENU_UNAUTH or "Not Enabled") .. "|r"
              elseif j.enabled then
                  stTxt = "|cff6ee07a" .. (L.JOURNEY_MENU_ON or "Recording") .. "|r"
              else
                  stTxt = "|cffe6a84c" .. (L.JOURNEY_MENU_OFF or "Paused") .. "|r"
              end
              return string.format(L.MENU_JOURNEY or "Adventure Journal: %s", stTxt)
          end)(),
          fn = function()
              m:Hide()
              if AN.Journey then AN.Journey:OpenWindow(false) end
          end },
        { label = gold .. (L.MENU_RESETPOS or "Reset Card Position"),
          fn = function()
              UI:ResetPosition()
              UI:Show(not AN.Player:IsPlaying())
              m:Hide()
          end },
        { label = "|cff999999" .. (L.MENU_CLOSE or "Close") .. "|r", fn = function() m:Hide() end },
    }

    self._menuItems = items
    for _, row in ipairs(m.rows) do row:Hide() end
    for _, sep in ipairs(m.seps) do sep:Hide() end

    local y = -32
    local rowIdx, sepIdx = 0, 0
    for _, it in ipairs(items) do
        if it.divider then
            sepIdx = sepIdx + 1
            local sep = m.seps[sepIdx]
            if sep then
                sep:ClearAllPoints()
                sep:SetPoint("TOPLEFT", 10, y - 3)
                sep:SetPoint("TOPRIGHT", -10, y - 3)
                sep:Show()
            end
            y = y - 8
        else
            rowIdx = rowIdx + 1
            local row = m.rows[rowIdx]
            if row then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 8, y)
                row:SetPoint("TOPRIGHT", -8, y)
                row.txt:SetText(it.label)
                row:SetScript("OnClick", it.fn)
                row:Show()
            end
            y = y - 21
        end
    end
    m:SetHeight(math.abs(y) + 8)
    m:ClearAllPoints()
    m:SetPoint("TOPRIGHT", anchorBtn, "BOTTOMLEFT", 6, 4)
    m:Show()
end

function UI:RefreshQuickMenu()
    if self.menu and self.menu:IsShown() and self.minimapBtn then
        self.menu:Hide()
        self:ToggleQuickMenu(self.minimapBtn)
    end
end

function UI:InitMinimapButton(db)
    if not Minimap then return end
    db.minimap = db.minimap or { hide = false, angle = 150, icon = "chronicle" }
    if db.minimap.angle == 215 then
        db.minimap.angle = 150
    end
    if not db.minimap.customIconMigrated then
        db.minimap.icon = "chronicle"
        db.minimap.customIconMigrated = true
    end

    local btn = CreateFrame("Button", "AzerothNarratorMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    local preset = ResolveMinimapIcon(db.minimap.icon)
    ApplyMinimapIconTexture(icon, preset.path)
    if btn.CreateMaskTexture and icon.AddMaskTexture then
        local mask = btn:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(icon)
        icon:AddMaskTexture(mask)
    end
    self.minimapIcon = icon

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local glow = btn:CreateTexture(nil, "OVERLAY", nil, 2)
    glow:SetSize(36, 36)
    glow:SetPoint("CENTER")
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(0.98, 0.74, 0.28, 0.0)
    self.minimapGlow = glow

    PositionMinimapButton(btn, db.minimap.angle or 150)

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            local angle = math.deg(math.atan2(cy - my, cx - mx))
            db.minimap.angle = angle
            PositionMinimapButton(self, angle)
        end)
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            UI:ToggleQuickMenu(self)
        else
            local isVisible = UI.frame:IsShown() and not (UI.fadeState and UI.fadeState.to == 0)
            if isVisible then
                if UI.menu and UI.menu:IsShown() then UI.menu:Hide() end
                UI:Hide()
            elseif AN.Player:IsPlaying() then
                if UI.menu and UI.menu:IsShown() then UI.menu:Hide() end
                UI.progressActive = true
                UI:Show(false)
            else
                UI:ToggleQuickMenu(self)
            end
        end
    end)

    btn:SetScript("OnEnter", function(self)
        local L = AN.L or {}
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(L.ADDON_TITLE or "AzerothNarrator", 0.98, 0.84, 0.48)
        local cur = AN.Player.current
        if cur then
            GameTooltip:AddLine(string.format(L.MM_PLAYING or "Now telling: %s", cur.title or cur.nodeId), 0.95, 0.90, 0.80, true)
        elseif UI.db and UI.db.enabled == false then
            GameTooltip:AddLine(L.MM_DISABLED or "Auto narration paused", 0.86, 0.46, 0.38)
        else
            GameTooltip:AddLine(L.MM_IDLE or "Awaiting the next tale", 0.72, 0.68, 0.60)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.MM_HINT_LEFT or "Left-Click: Show / Hide Story Card", 0.85, 0.78, 0.58)
        GameTooltip:AddLine(L.MM_HINT_RIGHT or "Right-Click: Quick Menu", 0.85, 0.78, 0.58)
        GameTooltip:AddLine(L.MM_HINT_DRAG or "Drag: Move around minimap", 0.65, 0.62, 0.56)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    self.minimapBtn = btn
    self:UpdateMinimapVisibility()
end
