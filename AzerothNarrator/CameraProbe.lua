-- AzerothNarrator CameraProbe & Opening Theater Director Prototype (v0.3.0 experimental)
-- Self-contained module:
--   1. AN.CameraProbe    — `/azn camtest` & `/azn camtest write`
--   2. AN.CameraDirector — Opening-stage ("sys_welcome_prologue" / "first_rest") Theater Mode prototype
--      * Keeps Storyteller Card strictly in user's placed position (never moves/re-anchors it)
--      * Silky native-engine motion: single-shot MoveViewLeftStart + cameraZoomSpeed/CameraZoomIn|Out
--        + gentle MoveViewDownStart skyline tilt + SaveView(5)/SetView(5) smooth restore
--      * Zero cameraFov stepping jitter; 2.35:1 burnished-gold letterbox + warm vignette + OOC HUD fade + audio ducking
local AN = _G.AzerothNarrator
if not AN then return end

------------------------------------------------------------------------
-- Shared Safe CVar / Addon Helpers
------------------------------------------------------------------------
local function GetCVarSafe(name)
    if C_CVar and C_CVar.GetCVar then
        local ok, v = pcall(C_CVar.GetCVar, name)
        if ok then return v end
    end
    if GetCVar then
        local ok, v = pcall(GetCVar, name)
        if ok then return v end
    end
    return nil
end

local function SetCVarSafe(name, value)
    if value == nil then return false end
    if C_CVar and C_CVar.SetCVar then
        local ok, res = pcall(C_CVar.SetCVar, name, tostring(value))
        if ok then return res ~= false end
    end
    if SetCVar then
        local ok, res = pcall(SetCVar, name, tostring(value))
        if ok then return res ~= false end
    end
    return false
end

local function IsAddonLoadedSafe(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
        if ok then return loaded and true or false end
    end
    if IsAddOnLoaded then
        local ok, loaded = pcall(IsAddOnLoaded, name)
        if ok then return loaded and true or false end
    end
    return false
end

local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function Lerp(a, b, t)
    return a + (b - a) * Clamp(t, 0, 1)
end

local function EaseInOutSine(t)
    t = Clamp(t, 0, 1)
    return 0.5 * (1 - math.cos(math.pi * t))
end

local function EaseOutCubic(t)
    t = Clamp(t, 0, 1)
    local inv = 1 - t
    return 1 - inv * inv * inv
end

local function SmoothRange(p, a, b)
    if p <= a then return 0 end
    if p >= b then return 1 end
    return EaseInOutSine((p - a) / math.max(b - a, 0.0001))
end

local function ApplyGradient(tex, orientation, r1, g1, b1, a1, r2, g2, b2, a2)
    if tex.SetGradient and CreateColor then
        local ok = pcall(tex.SetGradient, tex, orientation,
            CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
        if ok then return end
    end
    tex:SetColorTexture((r1 + r2) * 0.5, (g1 + g2) * 0.5, (b1 + b2) * 0.5, (a1 + a2) * 0.5)
end

------------------------------------------------------------------------
-- 1. Phase 0 Capability Probe (/azn camtest)
------------------------------------------------------------------------
local Probe = {}
AN.CameraProbe = Probe

local CAMERA_APIS = {
    "GetCameraZoom",
    "CameraZoomIn", "CameraZoomOut",
    "MoveViewInStart", "MoveViewInStop",
    "MoveViewOutStart", "MoveViewOutStop",
    "MoveViewLeftStart", "MoveViewLeftStop",
    "MoveViewRightStart", "MoveViewRightStop",
    "MoveViewUpStart", "MoveViewUpStop",
    "MoveViewDownStart", "MoveViewDownStop",
    "SaveView", "SetView", "FlipCameraYaw",
    "IsMouselooking", "GetUnitSpeed", "ConsoleExec",
}

local ACTIONCAM_CVARS = {
    "test_cameraOverShoulder",
    "test_cameraDynamicPitch",
    "test_cameraDynamicPitchBaseFovPad",
    "test_cameraDynamicPitchBaseFovPadFlying",
    "test_cameraDynamicPitchBaseFovPadDownScale",
    "test_cameraHeadMovementStrength",
    "test_cameraTargetFocusInteractEnable",
    "test_cameraTargetFocusInteractStrengthYaw",
    "test_cameraTargetFocusInteractStrengthPitch",
    "test_cameraTargetFocusEnemyEnable",
}

local GENERAL_CVARS = {
    "cameraFov",
    "cameraZoomSpeed",
    "cameraDistanceMaxZoomFactor",
    "cameraYawMoveSpeed",
    "cameraPitchMoveSpeed",
    "cameraSmoothStyle",
    "cameraViewBlendStyle",
    "Sound_MusicVolume",
    "Sound_AmbienceVolume",
}

local function ProbeWriteRestore(cvarName, testVal)
    local orig = GetCVarSafe(cvarName)
    if orig == nil then
        return cvarName .. "=NIL"
    end
    local setOk = SetCVarSafe(cvarName, testVal)
    local after = GetCVarSafe(cvarName)
    SetCVarSafe(cvarName, orig)
    local restored = GetCVarSafe(cvarName)
    local changed = (tostring(after) ~= tostring(orig))
    return string.format("%s: set=%s (%s->%s->%s)%s",
        cvarName,
        setOk and "ok" or "fail",
        tostring(orig), tostring(after), tostring(restored),
        changed and "" or " [UNCHANGED]")
end

function Probe:Run(arg)
    local mode = (arg or ""):lower()
    local lines = {}
    local function out(fmt, ...)
        local s = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)
        lines[#lines + 1] = s
        AN.Print(s)
    end

    if mode == "write" then
        local wasReg = UIParent and UIParent.IsEventRegistered
            and UIParent:IsEventRegistered("EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED")
        if wasReg and UIParent.UnregisterEvent then
            UIParent:UnregisterEvent("EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED")
        end
        out("=== CameraProbe WRITE TEST (立即还原) ===")
        out("1) %s", ProbeWriteRestore("test_cameraOverShoulder", "0.5"))
        out("2) %s", ProbeWriteRestore("test_cameraDynamicPitch", "1"))
        out("3) %s", ProbeWriteRestore("test_cameraDynamicPitchBaseFovPad", "0.65"))
        out("4) %s", ProbeWriteRestore("cameraZoomSpeed", "2"))
        out("5) %s", ProbeWriteRestore("cameraViewBlendStyle", "1"))
        if wasReg and UIParent.RegisterEvent then
            UIParent:RegisterEvent("EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED")
        end
        if AN.db then AN.db.lastCamWriteProbe = table.concat(lines, "\n") end
        return
    end

    local ver, build, _, toc = "", "", "", 0
    if GetBuildInfo then ver, build, _, toc = GetBuildInfo() end
    local zoom = GetCameraZoom and string.format("%.2f", GetCameraZoom()) or "N/A"
    local hasDC = IsAddonLoadedSafe("DynamicCam")

    out("=== CameraProbe 1.60.1 (只读探测) ===")
    out("Build: %s (%s) TOC=%s | Zoom=%s | DynamicCam=%s",
        tostring(ver), tostring(build), tostring(toc), zoom, hasDC and "YES" or "no")

    local missingApis = {}
    for _, fn in ipairs(CAMERA_APIS) do
        if type(_G[fn]) ~= "function" then missingApis[#missingApis + 1] = fn end
    end
    out("APIs: %d/%d OK%s", #CAMERA_APIS - #missingApis, #CAMERA_APIS,
        #missingApis > 0 and (" | Missing: " .. table.concat(missingApis, ", ")) or "")

    local acOk, genOk = {}, {}
    for _, name in ipairs(ACTIONCAM_CVARS) do
        local v = GetCVarSafe(name)
        if v ~= nil then acOk[#acOk + 1] = name:gsub("^test_camera", "") .. "=" .. tostring(v) end
    end
    for _, name in ipairs(GENERAL_CVARS) do
        local v = GetCVarSafe(name)
        if v ~= nil then genOk[#genOk + 1] = name .. "=" .. tostring(v) end
    end
    out("ActionCam OK (%d/%d): %s", #acOk, #ACTIONCAM_CVARS, table.concat(acOk, ", "))
    out("General OK (%d/%d): %s", #genOk, #GENERAL_CVARS, table.concat(genOk, ", "))
    if AN.db then AN.db.lastCamProbe = table.concat(lines, "\n") end
end

------------------------------------------------------------------------
-- 2. Opening Theater Director Prototype (AN.CameraDirector)
------------------------------------------------------------------------
local Director = {
    state = "idle",         -- "idle" | "active" | "exiting"
    initialized = false,
    hooksInstalled = false,
    nextManualTheater = false,
    expEventSuppressed = false,
    internalZoomCall = false,
    viewSaved = false,

    -- Active shot parameters
    shotStart = 0,
    shotDur = 35,
    exitStart = 0,
    exitDur = 1.8,
    indoors = false,
    allowActionCam = true,

    -- 3-Act milestones (each hardware command fires ONCE — zero Lua jitter!)
    actStage = 0,           -- 0=init, 1=Act1 push-in, 2=Act2 panorama pull-back & skyline tilt, 3=Act3 heroic close
    orbitRunning = false,
    pitchRunning = false,
    pitchStopAt = 0,

    -- Zoom anchors
    startZoom = 15,
    zClose = 8.5,
    zWide = 21.0,
    zHero = 12.0,

    -- Yield-first user takeover flags
    userTookZoom = false,
    userTookYaw = false,
    userMoved = false,
    uiForcedVisible = false,

    -- Current interpolated values (used for smooth dissolve out & deduplicating CVar writes)
    cur = {
        bars = 0,
        uiAlpha = 1,
        shoulder = 0,
        fovPad = 0,
        musicVol = 0.4,
        ambVol = 0.6,
    },
    lastSent = {},
    exitFrom = nil,
    orig = nil,
}
AN.CameraDirector = Director

local MANAGED_CVARS = {
    "test_cameraOverShoulder",
    "test_cameraDynamicPitch",
    "test_cameraDynamicPitchBaseFovPad",
    "cameraZoomSpeed",
    "cameraViewBlendStyle",
    "Sound_MusicVolume",
    "Sound_AmbienceVolume",
}

local function GetConfig()
    if AN.db and AN.db.camera then return AN.db.camera end
    return AN.DEFAULTS.camera
end

local function SetCVarIfChanged(name, numVal, fmt)
    local s = string.format(fmt or "%.3f", numVal)
    if Director.lastSent[name] == s then return end
    Director.lastSent[name] = s
    SetCVarSafe(name, s)
end

local function SuppressExperimentalPopup(suppress)
    if not UIParent then return end
    if suppress then
        if not Director.expEventSuppressed
            and UIParent.IsEventRegistered
            and UIParent:IsEventRegistered("EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED") then
            UIParent:UnregisterEvent("EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED")
            Director.expEventSuppressed = true
        end
    else
        if Director.expEventSuppressed and UIParent.RegisterEvent then
            UIParent:RegisterEvent("EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED")
            Director.expEventSuppressed = false
        end
    end
end

local function SetProtectedAlphaIgnore(enable)
    local targets = {
        AN.UI and AN.UI.frame,
        AN.UI and AN.UI.menu,
        GameTooltip,
    }
    for _, fr in ipairs(targets) do
        if fr and fr.SetIgnoreParentAlpha then
            pcall(fr.SetIgnoreParentAlpha, fr, enable and true or false)
        end
    end
end

local function StopOrbitOnly()
    if MoveViewLeftStop then pcall(MoveViewLeftStop) end
    if MoveViewRightStop then pcall(MoveViewRightStop) end
    Director.orbitRunning = false
end

local function StopPitchOnly()
    if MoveViewDownStop then pcall(MoveViewDownStop) end
    if MoveViewUpStop then pcall(MoveViewUpStop) end
    Director.pitchRunning = false
end

local function StopCameraMotion()
    StopOrbitOnly()
    StopPitchOnly()
    if MoveViewInStop then pcall(MoveViewInStop) end
    if MoveViewOutStop then pcall(MoveViewOutStop) end
end

local function RestoreZoomSpeedImmediately()
    if Director.orig and Director.orig.raw and Director.orig.raw["cameraZoomSpeed"] then
        SetCVarSafe("cameraZoomSpeed", Director.orig.raw["cameraZoomSpeed"])
        Director.lastSent["cameraZoomSpeed"] = nil
    end
end

-- Hardware-smooth single-shot zoom via WoW's native cameraZoomSpeed + CameraZoomIn/Out
-- (exact LibCamera:SetZoomUsingCVar technique — 100% engine-native, zero frame jitter!)
function Director:SmoothZoomTo(targetZoom, durationSec)
    if self.userTookZoom or self.userMoved or self.startZoom < 1.5 then return end
    if not (GetCameraZoom and CameraZoomIn and CameraZoomOut) then return end

    local cur = GetCameraZoom()
    local delta = targetZoom - cur
    if math.abs(delta) < 0.4 then return end

    -- WoW cameraZoomSpeed is in yards/sec (clamp cleanly to engine-friendly 1.2..25 range)
    local dur = math.max(1.5, durationSec or 4.0)
    local speed = Clamp(math.abs(delta) / dur, 1.2, 22.0)
    SetCVarSafe("cameraZoomSpeed", string.format("%.2f", speed))

    self.internalZoomCall = true
    if delta > 0 then
        pcall(CameraZoomOut, delta)
    else
        pcall(CameraZoomIn, -delta)
    end
    self.internalZoomCall = false
    AN.Debug("丝滑推拉：%.1f -> %.1f 码（速度 %.2f 码/秒，预计 %.1fs）", cur, targetZoom, speed, math.abs(delta) / speed)
end

-- Single-shot constant-velocity Orbit (called ONCE — zero Lua jitter!)
function Director:StartOrbit(degPerSec)
    local cfg = GetConfig()
    if not cfg.orbit or self.userTookYaw or self.userMoved or self.orbitRunning then return end
    if not MoveViewLeftStart then return end
    local yawSpeed = tonumber(GetCVarSafe("cameraYawMoveSpeed")) or 180
    local factor = Clamp(degPerSec / math.max(yawSpeed, 30), 0.005, 0.05)
    pcall(MoveViewLeftStart, factor)
    self.orbitRunning = true
end

-- Single-shot gentle upward skyline tilt (MoveViewDownStart lowers camera -> lens looks UP toward sky/peaks!)
function Director:StartSkylineTilt(degPerSec, durationSec)
    if self.userTookYaw or self.userMoved or self.pitchRunning then return end
    if not MoveViewDownStart then return end
    local pitchSpeed = tonumber(GetCVarSafe("cameraPitchMoveSpeed")) or 90
    local factor = Clamp(degPerSec / math.max(pitchSpeed, 20), 0.006, 0.05)
    pcall(MoveViewDownStart, factor)
    self.pitchRunning = true
    self.pitchStopAt = GetTime() + (durationSec or 3.5)
    AN.Debug("抬升天际线仰角：%.1f°/秒 持续 %.1fs", degPerSec, durationSec or 3.5)
end

local function IsMenuOrMapOpen()
    if GameMenuFrame and GameMenuFrame.IsShown and GameMenuFrame:IsShown() then return true end
    if WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() then return true end
    if CharacterFrame and CharacterFrame.IsShown and CharacterFrame:IsShown() then return true end
    if SpellBookFrame and SpellBookFrame.IsShown and SpellBookFrame:IsShown() then return true end
    if QuestLogFrame and QuestLogFrame.IsShown and QuestLogFrame:IsShown() then return true end
    return false
end

------------------------------------------------------------------------
-- Cinema Overlay Frame (2.35:1 Letterbox Bars + Warm Hearth Vignette)
-- Strictly BACKGROUND strata & EnableMouse(false): Zero Combat Taint!
-- Never moves or touches AzerothNarratorFrame position!
------------------------------------------------------------------------
function Director:EnsureCinemaOverlay()
    if self.overlay then return self.overlay end

    local ov = CreateFrame("Frame", "AzerothNarratorCinemaOverlay", UIParent)
    ov:SetAllPoints(UIParent)
    ov:SetFrameStrata("BACKGROUND")
    ov:SetFrameLevel(1)
    ov:EnableMouse(false)
    if ov.SetIgnoreParentAlpha then
        pcall(ov.SetIgnoreParentAlpha, ov, true)
    end

    local vigTop = ov:CreateTexture(nil, "BACKGROUND")
    vigTop:SetPoint("TOPLEFT", ov, "TOPLEFT", 0, 0)
    vigTop:SetPoint("TOPRIGHT", ov, "TOPRIGHT", 0, 0)
    vigTop:SetHeight(160)
    vigTop:SetColorTexture(1, 1, 1, 1)
    ApplyGradient(vigTop, "VERTICAL", 0.04, 0.025, 0.012, 0.0, 0.04, 0.025, 0.012, 0.40)

    local vigBot = ov:CreateTexture(nil, "BACKGROUND")
    vigBot:SetPoint("BOTTOMLEFT", ov, "BOTTOMLEFT", 0, 0)
    vigBot:SetPoint("BOTTOMRIGHT", ov, "BOTTOMRIGHT", 0, 0)
    vigBot:SetHeight(180)
    vigBot:SetColorTexture(1, 1, 1, 1)
    ApplyGradient(vigBot, "VERTICAL", 0.04, 0.025, 0.012, 0.44, 0.04, 0.025, 0.012, 0.0)

    local vigLeft = ov:CreateTexture(nil, "BACKGROUND")
    vigLeft:SetPoint("TOPLEFT", ov, "TOPLEFT", 0, 0)
    vigLeft:SetPoint("BOTTOMLEFT", ov, "BOTTOMLEFT", 0, 0)
    vigLeft:SetWidth(150)
    vigLeft:SetColorTexture(1, 1, 1, 1)
    ApplyGradient(vigLeft, "HORIZONTAL", 0.04, 0.025, 0.012, 0.32, 0.04, 0.025, 0.012, 0.0)

    local vigRight = ov:CreateTexture(nil, "BACKGROUND")
    vigRight:SetPoint("TOPRIGHT", ov, "TOPRIGHT", 0, 0)
    vigRight:SetPoint("BOTTOMRIGHT", ov, "BOTTOMRIGHT", 0, 0)
    vigRight:SetWidth(150)
    vigRight:SetColorTexture(1, 1, 1, 1)
    ApplyGradient(vigRight, "HORIZONTAL", 0.04, 0.025, 0.012, 0.0, 0.04, 0.025, 0.012, 0.32)

    local topBar = CreateFrame("Frame", nil, ov)
    topBar:SetPoint("TOPLEFT", ov, "TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", ov, "TOPRIGHT", 0, 0)
    topBar:SetHeight(1)
    topBar:EnableMouse(false)
    local topBg = topBar:CreateTexture(nil, "ARTWORK")
    topBg:SetAllPoints()
    topBg:SetColorTexture(0.015, 0.012, 0.010, 0.96)
    local topLine = topBar:CreateTexture(nil, "OVERLAY")
    topLine:SetPoint("BOTTOMLEFT", 0, 0)
    topLine:SetPoint("BOTTOMRIGHT", 0, 0)
    topLine:SetHeight(1)
    topLine:SetColorTexture(0.76, 0.58, 0.28, 0.48)

    local botBar = CreateFrame("Frame", nil, ov)
    botBar:SetPoint("BOTTOMLEFT", ov, "BOTTOMLEFT", 0, 0)
    botBar:SetPoint("BOTTOMRIGHT", ov, "BOTTOMRIGHT", 0, 0)
    botBar:SetHeight(1)
    botBar:EnableMouse(false)
    local botBg = botBar:CreateTexture(nil, "ARTWORK")
    botBg:SetAllPoints()
    botBg:SetColorTexture(0.015, 0.012, 0.010, 0.96)
    local botLine = botBar:CreateTexture(nil, "OVERLAY")
    botLine:SetPoint("TOPLEFT", 0, 0)
    botLine:SetPoint("TOPRIGHT", 0, 0)
    botLine:SetHeight(1)
    botLine:SetColorTexture(0.76, 0.58, 0.28, 0.48)

    ov.topBar = topBar
    ov.botBar = botBar
    ov:Hide()
    self.overlay = ov
    return ov
end

function Director:ApplyCinemaVisuals(barFrac, uiAlpha)
    local cfg = GetConfig()
    local ov = self:EnsureCinemaOverlay()
    if cfg.letterbox and barFrac > 0.002 then
        local scrH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 768
        local targetH = math.floor(Clamp(scrH * 0.075, 48, 86))
        local h = math.max(1, targetH * barFrac)
        ov.topBar:SetHeight(h)
        ov.botBar:SetHeight(h)
        ov:SetAlpha(Clamp(barFrac * 1.25, 0, 1))
        if not ov:IsShown() then ov:Show() end
    else
        if ov:IsShown() then ov:Hide() end
    end

    if UIParent and UIParent.SetAlpha then
        local safeAlpha = Clamp(uiAlpha, 0, 1)
        if not cfg.fadeUI or self.uiForcedVisible or (InCombatLockdown and InCombatLockdown()) or IsMenuOrMapOpen() then
            safeAlpha = 1
        end
        if math.abs((UIParent:GetAlpha() or 1) - safeAlpha) > 0.004 then
            UIParent:SetAlpha(safeAlpha)
        end
    end
end

------------------------------------------------------------------------
-- CVar Vault: Crash-Safe Snapshot & Restore
------------------------------------------------------------------------
function Director:RestoreFromVault(backupTable)
    if type(backupTable) ~= "table" then return end
    SuppressExperimentalPopup(true)
    for _, name in ipairs(MANAGED_CVARS) do
        if backupTable[name] ~= nil then
            SetCVarSafe(name, backupTable[name])
        end
    end
    -- If the user originally had ActionCam completely off, call ResetTestCVars()
    -- so Blizzard's client leaves zero experimental-CVar warning flag behind even if addon is later removed.
    local origSh = tonumber(backupTable["test_cameraOverShoulder"]) or 0
    local origDp = tonumber(backupTable["test_cameraDynamicPitch"]) or 0
    if origSh == 0 and origDp == 0 then
        if C_CVar and C_CVar.ResetTestCVars then
            pcall(C_CVar.ResetTestCVars)
        elseif ResetTestCVars then
            pcall(ResetTestCVars)
        end
    end
    SuppressExperimentalPopup(false)
end

function Director:SnapshotCVars()
    if self.orig then return end
    local raw = {}
    for _, name in ipairs(MANAGED_CVARS) do
        local v = GetCVarSafe(name)
        if v ~= nil then raw[name] = tostring(v) end
    end
    if AN.db then AN.db.camBackup = raw end
    self.orig = {
        raw = raw,
        shoulder = tonumber(raw["test_cameraOverShoulder"]) or 0,
        dynamicPitch = tonumber(raw["test_cameraDynamicPitch"]) or 0,
        fovPad = tonumber(raw["test_cameraDynamicPitchBaseFovPad"]) or 0.4,
        musicVol = tonumber(raw["Sound_MusicVolume"]) or 0.4,
        ambVol = tonumber(raw["Sound_AmbienceVolume"]) or 0.6,
    }
    self.cur.shoulder = self.orig.shoulder
    self.cur.fovPad = (self.orig.dynamicPitch == 1) and self.orig.fovPad or 0
    self.cur.musicVol = self.orig.musicVol
    self.cur.ambVol = self.orig.ambVol
    wipe(self.lastSent)
end

function Director:ClearVault()
    self.orig = nil
    self.viewSaved = false
    wipe(self.lastSent)
    if AN.db then AN.db.camBackup = nil end
end

function Director:RestoreImmediate()
    StopCameraMotion()
    self.state = "idle"
    self.exitFrom = nil
    self.actStage = 0
    self.cur.bars = 0
    self.cur.uiAlpha = 1
    if self.ticker then self.ticker:Hide() end
    if self.overlay then self.overlay:Hide() end
    if UIParent and UIParent.SetAlpha then UIParent:SetAlpha(1) end
    SetProtectedAlphaIgnore(false)
    if self.orig and self.orig.raw then
        self:RestoreFromVault(self.orig.raw)
    elseif AN.db and AN.db.camBackup then
        self:RestoreFromVault(AN.db.camBackup)
    end
    self:ClearVault()
end

------------------------------------------------------------------------
-- Init & Secure Hooks (Crash Recovery + Manual Scroll Detection)
------------------------------------------------------------------------
function Director:Init()
    if self.initialized then return end
    self.initialized = true

    -- One-time migration: put experimental camera module into dormant (OFF) state for existing test profiles
    if AN.db and AN.db.camera and not AN.db.camera.dormantMigrated then
        AN.db.camera.enabled = false
        AN.db.camera.dormantMigrated = true
    end

    if AN.db and type(AN.db.camBackup) == "table" then
        self:RestoreFromVault(AN.db.camBackup)
        AN.db.camBackup = nil
        AN.Debug("检测到上次未完成的剧场镜头快照，已自动安全还原全部 CVar。")
    end

    if not self.hooksInstalled then
        self.hooksInstalled = true
        if hooksecurefunc then
            local function onManualZoom()
                if not Director.internalZoomCall and (Director.state == "active" or Director.state == "exiting") then
                    Director.userTookZoom = true
                    RestoreZoomSpeedImmediately()
                end
            end
            if type(CameraZoomIn) == "function" then hooksecurefunc("CameraZoomIn", onManualZoom) end
            if type(CameraZoomOut) == "function" then hooksecurefunc("CameraZoomOut", onManualZoom) end
        end
        if GameMenuFrame and GameMenuFrame.HookScript then
            GameMenuFrame:HookScript("OnShow", function()
                if Director.state ~= "idle" and UIParent and UIParent.SetAlpha then
                    Director.uiForcedVisible = true
                    UIParent:SetAlpha(1)
                end
            end)
        end
    end

    local tf = CreateFrame("Frame")
    tf:Hide()
    tf:SetScript("OnUpdate", function(_, elapsed)
        Director:OnUpdate(elapsed)
    end)
    self.ticker = tf
end

------------------------------------------------------------------------
-- Lifecycle: Opening-Stage Scope Filter, Begin Shot, 3-Act Choreography, Exit
------------------------------------------------------------------------
function Director:ShouldDirect(cur)
    if not cur then return false end
    local cfg = GetConfig()
    if not cfg or not cfg.enabled then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    if AN.IsInFlight and AN.IsInFlight() then return false end
    if InCinematic and InCinematic() then return false end

    if self.nextManualTheater then
        self.nextManualTheater = false
        return true
    end
    if cur.nodeId == "sys_welcome_prologue" or cur.triggerType == "first_rest" then
        return true
    end
    return false
end

function Director:OnNarrationStart(cur, totalDur)
    if not self.initialized then self:Init() end
    if not self:ShouldDirect(cur) then
        if self.state ~= "idle" then self:BeginExit(1.2) end
        return
    end

    local cfg = GetConfig()
    local hasDC = IsAddonLoadedSafe("DynamicCam")
    self.allowActionCam = not (hasDC and cfg.respectDynamicCam)

    self:SnapshotCVars()
    StopCameraMotion()

    -- Save exact pre-cutscene (yaw, pitch, zoom) into slot 5 ONCE before moving camera
    if not self.viewSaved and SaveView then
        pcall(SaveView, 5)
        self.viewSaved = true
    end

    self.indoors = (IsIndoors and IsIndoors()) and true or false
    self.shotStart = GetTime()
    self.shotDur = math.max(12, tonumber(totalDur) or 35)
    self.actStage = 0
    self.userTookZoom = false
    self.userTookYaw = false
    self.userMoved = (GetUnitSpeed and (GetUnitSpeed("player") or 0) > 0.1) and true or false
    self.uiForcedVisible = self.userMoved

    -- Compute unmistakably clear, indoor/outdoor-adapted 3-act zoom anchors
    local curZoom = (GetCameraZoom and GetCameraZoom()) or 15
    local maxFactor = tonumber(GetCVarSafe("cameraDistanceMaxZoomFactor")) or 1.9
    local maxZoom = math.max(15, maxFactor * 15)
    self.startZoom = curZoom
    if self.indoors then
        self.zClose = Clamp(curZoom - 2.5, 5.2, 7.2)
        self.zWide  = Clamp(self.zClose + 3.8, 8.8, math.min(maxZoom, 11.5))
        self.zHero  = Clamp(self.zClose + 1.4, 6.5, 8.6)
    else
        -- Act 1: intimate hero shot (~8.5yd) -> Act 2: grand panoramic sweep (~20-23yd) -> Act 3: heroic close (~11.5yd)
        self.zClose = Clamp(math.min(curZoom - 2.5, 9.0), 7.2, 9.5)
        self.zWide  = Clamp(math.max(curZoom + 6.0, self.zClose + 12.0), 19.0, math.min(maxZoom, 24.5))
        self.zHero  = Clamp(self.zClose + 3.0, 10.5, 13.0)
    end

    -- Enable DynamicPitch smoothly with zero vertical jump
    if self.allowActionCam then
        SuppressExperimentalPopup(true)
        if self.orig.dynamicPitch == 0 then
            SetCVarSafe("test_cameraDynamicPitchBaseFovPad", "0")
            SetCVarSafe("test_cameraDynamicPitch", "1")
            self.cur.fovPad = 0
        end
    end

    SetProtectedAlphaIgnore(true)
    self.state = "active"
    self.exitFrom = nil
    if self.ticker then self.ticker:Show() end
    AN.Debug("开场剧场启动（%s，%.1fs | 景别 %.1f -> %.1f -> %.1f -> %.1f 码）",
        self.indoors and "室内" or "室外", self.shotDur, self.startZoom, self.zClose, self.zWide, self.zHero)
end

function Director:BeginExit(duration)
    if self.state == "idle" then return end
    StopCameraMotion()
    RestoreZoomSpeedImmediately()

    self.state = "exiting"
    self.exitStart = GetTime()
    self.exitDur = math.max(0.2, duration or 1.8)
    self.exitFrom = {
        bars = self.cur.bars,
        uiAlpha = self.cur.uiAlpha,
        shoulder = self.cur.shoulder,
        fovPad = self.cur.fovPad,
        musicVol = self.cur.musicVol,
        ambVol = self.cur.ambVol,
    }

    -- Smoothly glide full camera (yaw + pitch + zoom) back to pre-cutscene view ONLY if user never took over!
    if self.viewSaved and not self.userMoved and not self.userTookYaw and not self.userTookZoom
        and self.exitDur >= 0.7 and SetView then
        SetCVarSafe("cameraViewBlendStyle", "1")
        pcall(SetView, 5)
        AN.Debug("落幕溶镜：平滑复归开播前的完整视角（朝向 + 俯仰 + 景别）。")
    else
        AN.Debug("落幕溶镜：因中途手动操控过镜头/移动，尊重当前视角不回拽，仅平滑还原黑边、界面与偏肩。")
    end

    if self.ticker then self.ticker:Show() end
end

function Director:OnNarrationStop(_, finalState)
    if self.state == "idle" then return end
    local dur = (finalState == "interrupted" or finalState == "skipped") and 0.85 or 1.8
    self:BeginExit(dur)
end

function Director:OnCombatStart()
    if self.state == "idle" then return end
    StopCameraMotion()
    RestoreZoomSpeedImmediately()
    self.uiForcedVisible = true
    self.userMoved = true
    if UIParent and UIParent.SetAlpha then UIParent:SetAlpha(1) end
    self.cur.uiAlpha = 1
    self:BeginExit(0.25)
end

function Director:OnUpdate(dt)
    local cfg = GetConfig()

    -- Continuous player takeover detection (Yield-First Rule)
    if self.state == "active" then
        if InCombatLockdown and InCombatLockdown() then
            self:OnCombatStart()
            return
        end
        local overCard = AN.UI and AN.UI.frame and AN.UI.frame.IsMouseOver and AN.UI.frame:IsMouseOver()
        local dragging = (IsMouselooking and IsMouselooking())
            or (IsMouseButtonDown and not overCard and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")))
        if dragging and not self.userTookYaw then
            self.userTookYaw = true
            StopOrbitOnly()
            StopPitchOnly()
            AN.Debug("检测到手动拖动视角，已停止自动环绕与仰角。")
        end
        if GetUnitSpeed and (GetUnitSpeed("player") or 0) > 0.1 then
            if not self.userMoved then
                self.userMoved = true
                self.uiForcedVisible = true
                StopCameraMotion()
                RestoreZoomSpeedImmediately()
                AN.Debug("检测到角色开始移动，镜头与界面立即交还操控权。")
            end
        end
        if self.pitchRunning and GetTime() >= self.pitchStopAt then
            StopPitchOnly()
        end
    end

    if self.state == "active" then
        local elapsed = GetTime() - self.shotStart
        local p = Clamp(elapsed / self.shotDur, 0, 1)

        -- 1. Letterbox & HUD fade-in (1.4s smooth glide)
        self.cur.bars = EaseOutCubic(elapsed / 1.4)
        local targetUiAlpha = (cfg.fadeUI and not self.uiForcedVisible and not IsMenuOrMapOpen()) and 0.0 or 1.0
        local uiStep = math.min(1, dt * (targetUiAlpha > self.cur.uiAlpha and 3.5 or 1.4))
        self.cur.uiAlpha = Lerp(self.cur.uiAlpha, targetUiAlpha, uiStep)
        self:ApplyCinemaVisuals(self.cur.bars, self.cur.uiAlpha)

        -- 2. Audio ducking (1.0s gentle fade down)
        if cfg.audioDuck and self.orig then
            local duckT = EaseInOutSine(elapsed / 1.0)
            self.cur.musicVol = Lerp(self.orig.musicVol, self.orig.musicVol * 0.35, duckT)
            self.cur.ambVol = Lerp(self.orig.ambVol, self.orig.ambVol * 0.65, duckT)
            SetCVarIfChanged("Sound_MusicVolume", self.cur.musicVol, "%.3f")
            SetCVarIfChanged("Sound_AmbienceVolume", self.cur.ambVol, "%.3f")
        end

        -- 3. Smooth ActionCam Framing (OverShoulder + DynamicPitch ONLY; never step cameraFov!)
        if self.allowActionCam and self.orig then
            local shPeak = self.indoors and 0.95 or 1.25
            local shMid  = self.indoors and 1.05 or 1.35
            local shEnd  = self.indoors and 0.50 or 0.55
            local sh
            if p < 0.18 then
                sh = Lerp(self.orig.shoulder, shPeak, SmoothRange(p, 0.00, 0.18))
            elseif p < 0.72 then
                sh = Lerp(shPeak, shMid, SmoothRange(p, 0.18, 0.72))
            else
                sh = Lerp(shMid, shEnd, SmoothRange(p, 0.72, 0.95))
            end
            self.cur.shoulder = sh
            SetCVarIfChanged("test_cameraOverShoulder", sh, "%.3f")

            local padStart = (self.orig.dynamicPitch == 1) and self.orig.fovPad or 0
            local padAct1  = self.indoors and 0.20 or 0.32
            local padAct2  = self.indoors and 0.28 or 0.55
            local padAct3  = self.indoors and 0.20 or 0.30
            local pad
            if p < 0.24 then
                pad = Lerp(padStart, padAct1, SmoothRange(p, 0.00, 0.24))
            elseif p < 0.72 then
                pad = Lerp(padAct1, padAct2, SmoothRange(p, 0.24, 0.72))
            else
                pad = Lerp(padAct2, padAct3, SmoothRange(p, 0.72, 0.95))
            end
            self.cur.fovPad = pad
            SetCVarIfChanged("test_cameraDynamicPitchBaseFovPad", pad, "%.3f")
        end

        -- 4. Three-Act Single-Shot Native Camera Beats (zero jitter!)
        -- Act 1 (0% -> 26%): Hearth Push-In + Silky Constant-Speed Orbit
        if self.actStage == 0 and elapsed >= 0.3 then
            self.actStage = 1
            self:SmoothZoomTo(self.zClose, math.max(3.0, self.shotDur * 0.20))
            self:StartOrbit(self.indoors and 2.2 or 3.6)
        end

        -- Act 2 (26% -> 72%): Grand Panoramic Pull-Back + Gentle Skyline Tilt Up!
        if self.actStage == 1 and p >= 0.26 then
            self.actStage = 2
            self:SmoothZoomTo(self.zWide, math.max(5.5, self.shotDur * 0.36))
            if not self.indoors then
                self:StartSkylineTilt(2.0, 3.6) -- gentle +7.2 deg upward tilt to reveal sky & peaks
            end
        end

        -- Act 3 (72% -> 100%): Steady Heroic Closing Focus ("书写传奇的人，是你")
        if self.actStage == 2 and p >= 0.72 then
            self.actStage = 3
            StopOrbitOnly()
            StopPitchOnly()
            self:SmoothZoomTo(self.zHero, math.max(3.5, self.shotDur * 0.22))
        end

    elseif self.state == "exiting" then
        local t = Clamp((GetTime() - self.exitStart) / self.exitDur, 0, 1)
        local e = EaseInOutSine(t)
        local from = self.exitFrom or self.cur

        self.cur.bars = Lerp(from.bars or 0, 0, e)
        self.cur.uiAlpha = Lerp(from.uiAlpha or 1, 1, EaseOutCubic(math.min(1, t * 1.35)))
        self:ApplyCinemaVisuals(self.cur.bars, self.cur.uiAlpha)

        if self.orig then
            if cfg.audioDuck then
                self.cur.musicVol = Lerp(from.musicVol or self.orig.musicVol, self.orig.musicVol, e)
                self.cur.ambVol = Lerp(from.ambVol or self.orig.ambVol, self.orig.ambVol, e)
                SetCVarIfChanged("Sound_MusicVolume", self.cur.musicVol, "%.3f")
                SetCVarIfChanged("Sound_AmbienceVolume", self.cur.ambVol, "%.3f")
            end

            if self.allowActionCam then
                self.cur.shoulder = Lerp(from.shoulder or 0, self.orig.shoulder, e)
                SetCVarIfChanged("test_cameraOverShoulder", self.cur.shoulder, "%.3f")

                local targetPad = (self.orig.dynamicPitch == 1) and self.orig.fovPad or 0
                self.cur.fovPad = Lerp(from.fovPad or 0, targetPad, e)
                SetCVarIfChanged("test_cameraDynamicPitchBaseFovPad", self.cur.fovPad, "%.3f")
            end
        end

        if t >= 1 then
            self:RestoreImmediate()
        end
    else
        if self.ticker then self.ticker:Hide() end
    end
end

------------------------------------------------------------------------
-- Slash Commands: /azn cam ... & /azn camdemo
------------------------------------------------------------------------
function Director:HandleCommand(arg)
    local cfg = GetConfig()
    local a, b = (arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    a = (a or ""):lower()
    b = (b or ""):lower()
    local isEn = (AN.UI_LOCALE == "enUS")
    local function toggle(val, cur)
        if val == "on" then return true elseif val == "off" then return false end
        return not cur
    end
    local function onOff(v) return v and (isEn and "ON" or "开") or (isEn and "OFF" or "关") end

    if a == "demo" then
        cfg.enabled = true
        AN.Scheduler:Enqueue("sys_welcome_prologue", true)
    elseif a == "here" then
        cfg.enabled = true
        self.nextManualTheater = true
        if not AN.TriggerCurrentZoneManual() then
            self.nextManualTheater = false
        end
    elseif a == "reset" or a == "stop" then
        self:RestoreImmediate()
        AN.Print(isEn and "Theater camera reset and all CVars restored." or "已立即还原全部剧场镜头与界面状态。")
    elseif a == "on" or a == "off" then
        cfg.enabled = (a == "on")
        if not cfg.enabled then self:RestoreImmediate() end
        AN.Print(isEn and ("Opening theater camera: " .. onOff(cfg.enabled)) or ("开场剧场镜头：" .. onOff(cfg.enabled)))
    elseif a == "fade" or a == "ui" then
        cfg.fadeUI = toggle(b, cfg.fadeUI)
        if not cfg.fadeUI and UIParent then UIParent:SetAlpha(1) end
        AN.Print(isEn and ("Theater HUD fade: " .. onOff(cfg.fadeUI)) or ("剧场脱战清屏（保持说书卡不动）：" .. onOff(cfg.fadeUI)))
    elseif a == "orbit" then
        cfg.orbit = toggle(b, cfg.orbit)
        if not cfg.orbit then StopOrbitOnly() end
        AN.Print(isEn and ("Theater slow orbit: " .. onOff(cfg.orbit)) or ("剧场静止慢环绕：" .. onOff(cfg.orbit)))
    elseif a == "bars" or a == "letterbox" then
        cfg.letterbox = toggle(b, cfg.letterbox)
        if not cfg.letterbox and self.overlay then self.overlay:Hide() end
        AN.Print(isEn and ("Theater letterbox & vignette: " .. onOff(cfg.letterbox)) or ("宽银幕黑边与暖暗角：" .. onOff(cfg.letterbox)))
    elseif a == "duck" or a == "music" then
        cfg.audioDuck = toggle(b, cfg.audioDuck)
        AN.Print(isEn and ("Theater music ducking: " .. onOff(cfg.audioDuck)) or ("播讲背景乐平滑压低：" .. onOff(cfg.audioDuck)))
    else
        AN.Print(isEn
            and string.format("Opening Theater Camera: %s | bars=%s | fadeUI=%s | orbit=%s | audioDuck=%s (state=%s)",
                onOff(cfg.enabled), onOff(cfg.letterbox), onOff(cfg.fadeUI), onOff(cfg.orbit), onOff(cfg.audioDuck), self.state)
            or string.format("开场剧场镜头：%s | 黑边暗角=%s | 脱战清屏=%s | 慢环绕=%s | 压背景乐=%s（仅开场序幕生效；/azn camdemo 试看，/azn cam on|off|bars|fade|orbit|duck|here|reset）",
                onOff(cfg.enabled), onOff(cfg.letterbox), onOff(cfg.fadeUI), onOff(cfg.orbit), onOff(cfg.audioDuck), self.state))
    end
end
