-- AzerothNarrator Player: Pluggable VoicePack PlaySoundFile + Native TTS fallback
local AN = _G.AzerothNarrator
if not AN then return end

local Player = {
    current = nil, -- { nodeId, scriptId, voicePack, title, text, segments, index, kind, handle, segStarted }
    lastItem = nil,
    token = 0,
    bgSoundPrev = nil,
    stats = { ttsStarted = 0, ttsFinished = 0, ttsFailed = 0, speakErrors = 0, audioPlayed = 0 },
}
AN.Player = Player

local BG_CVAR = "Sound_EnableSoundWhenGameIsInBG"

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
    if C_CVar and C_CVar.SetCVar then
        local ok = pcall(C_CVar.SetCVar, name, tostring(value))
        if ok then return true end
    end
    if SetCVar then
        local ok = pcall(SetCVar, name, tostring(value))
        if ok then return true end
    end
    return false
end

function Player:AcquireBgSound()
    if AN.db and AN.db.keepBgSound == false then return end
    if self.bgSoundPrev ~= nil then return end
    if InCombatLockdown and InCombatLockdown() then return end
    local cur = GetCVarSafe(BG_CVAR)
    if cur == "0" or cur == 0 then
        if SetCVarSafe(BG_CVAR, "1") then
            self.bgSoundPrev = "0"
            AN.Debug("播讲期间临时开启背景声音（防止切出窗口断音）")
        end
    end
end

function Player:ReleaseBgSound(immediate)
    if self.bgSoundPrev == nil then return end
    local function doRestore()
        if self.bgSoundPrev ~= nil and (immediate or not self:IsPlaying()) then
            if not immediate and InCombatLockdown and InCombatLockdown() then
                return -- defer until PLAYER_REGEN_ENABLED or PLAYER_LOGOUT
            end
            local prev = self.bgSoundPrev
            self.bgSoundPrev = nil
            SetCVarSafe(BG_CVAR, prev)
            AN.Debug("播讲结束，已恢复背景声音设置（%s）", tostring(prev))
        end
    end
    if immediate then
        doRestore()
    else
        C_Timer.After(0.5, doRestore)
    end
end

local CN_VOICE_HINTS = { "Chinese", "China", "Huihui", "Kangkang", "Yaoyao", "Xiaoxiao", "Yunxi", "中文", "普通话" }
local EN_VOICE_HINTS = { "English", "United States", "United Kingdom", "Zira", "David", "Mark", "Aria", "Jenny", "Guy", "Hazel", "Sonia" }

local function IsEnglishLocale(locale)
    return type(locale) == "string" and locale:lower():sub(1, 2) == "en"
end

local function UI(method, ...)
    if AN.UI and AN.UI[method] then AN.UI[method](AN.UI, ...) end
end

local function Director(method, ...)
    if AN.CameraDirector and AN.CameraDirector[method] then
        pcall(AN.CameraDirector[method], AN.CameraDirector, ...)
    end
end

function Player:GetVoiceID(locale)
    if AN.db and AN.db.voiceID then return AN.db.voiceID end
    local hints = IsEnglishLocale(locale) and EN_VOICE_HINTS or CN_VOICE_HINTS
    local voices = C_VoiceChat and C_VoiceChat.GetTtsVoices and C_VoiceChat.GetTtsVoices()
    if voices then
        for _, v in ipairs(voices) do
            for _, hint in ipairs(hints) do
                if v.name and v.name:find(hint, 1, true) then return v.voiceID end
            end
        end
    end
    if TextToSpeech_GetSelectedVoice and Enum and Enum.TtsVoiceType then
        local ok, v = pcall(TextToSpeech_GetSelectedVoice, Enum.TtsVoiceType.Standard)
        if ok and v and v.voiceID then return v.voiceID end
    end
    if voices and voices[1] then return voices[1].voiceID end
    return 0
end

function Player:GetRate()
    if AN.db and AN.db.rate then return AN.db.rate end
    if C_TTSSettings and C_TTSSettings.GetSpeechRate then return C_TTSSettings.GetSpeechRate() or 0 end
    return 0
end

function Player:GetVolume()
    if AN.db and AN.db.volume then return AN.db.volume end
    if C_TTSSettings and C_TTSSettings.GetSpeechVolume then return C_TTSSettings.GetSpeechVolume() or 100 end
    return 100
end

local function SpeakSegment(text, locale)
    if not (C_VoiceChat and C_VoiceChat.SpeakText) then
        return false, (AN.L and AN.L.TTS_UNAVAILABLE) or "C_VoiceChat.SpeakText unavailable"
    end
    local voice, rate, vol = Player:GetVoiceID(locale), Player:GetRate(), Player:GetVolume()
    -- WoW Forever 1.60.1 signature: (voiceID, text, rate, volume, overlap)
    local ok, err = pcall(C_VoiceChat.SpeakText, voice, text, rate, vol, false)
    if not ok then
        local dest = (Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback) or 1
        ok, err = pcall(C_VoiceChat.SpeakText, voice, text, dest, rate, vol)
    end
    if not ok then Player.stats.speakErrors = Player.stats.speakErrors + 1 end
    return ok, err
end

local function StopTTS()
    if C_VoiceChat and C_VoiceChat.StopSpeakingText then
        pcall(C_VoiceChat.StopSpeakingText)
    end
end

local function EstimateSeconds(text, locale)
    local factor = 1 + (Player:GetRate() or 0) * 0.08
    if factor < 0.4 then factor = 0.4 end
    local baseCharsPerSec = IsEnglishLocale(locale) and 14.5 or 3.9
    return AN.CharCount(text) / (baseCharsPerSec * factor) + 0.6
end

local function NotifyFinished(item, finalState)
    if AN.Scheduler and AN.Scheduler.OnTrackFinished then
        AN.Scheduler:OnTrackFinished(item, finalState)
    end
end

local function AdvanceTTSSegment(expectedToken)
    local cur = Player.current
    if expectedToken ~= Player.token or not cur or cur.kind ~= "tts" then return end
    cur.index = cur.index + 1
    local seg = cur.segments[cur.index]
    if not seg then
        Player.token = Player.token + 1
        Player.current = nil
        Player:ReleaseBgSound(false)
        Director("OnNarrationStop", cur, "completed")
        NotifyFinished(cur, "completed")
        return
    end
    Player.token = Player.token + 1
    local myToken = Player.token
    cur.segStarted = GetTime()
    local ok, err = SpeakSegment(seg, cur.locale)
    if not ok then
        AN.Print((AN.L and AN.L.TTS_FAIL_FMT) or "Native TTS failed: %s", tostring(err))
    end
    UI("OnSegment", cur, seg)
    C_Timer.After(EstimateSeconds(seg, cur.locale), function()
        AdvanceTTSSegment(myToken)
    end)
end

local function StartAudio(cur, audio, queuedCount)
    Player:AcquireBgSound()
    Player.token = Player.token + 1
    local myToken = Player.token
    local chan = (AN.db and AN.db.soundChannel) or "Dialog"
    local willPlay, handle = PlaySoundFile(audio.file, chan)
    if not willPlay then
        Player:ReleaseBgSound(false)
        AN.Debug("音频文件无法播放（新增音频需重启客户端）：%s", tostring(audio.file))
        return false
    end
    Player.stats.audioPlayed = Player.stats.audioPlayed + 1
    cur.kind = "audio"
    cur.handle = handle

    local total = (audio.dur and audio.dur > 0) and audio.dur or EstimateSeconds(cur.text, cur.locale)
    cur.duration = total
    UI("OnStart", cur, queuedCount, total)
    Director("OnNarrationStart", cur, total)

    local totalChars = 0
    for _, s in ipairs(cur.segments) do totalChars = totalChars + AN.CharCount(s) end
    local elapsed = 0
    for idx, s in ipairs(cur.segments) do
        local at = elapsed
        C_Timer.After(at, function()
            if myToken == Player.token and Player.current == cur then
                cur.index = idx
                UI("OnSegment", cur, s)
            end
        end)
        elapsed = elapsed + total * AN.CharCount(s) / math.max(totalChars, 1)
    end
    C_Timer.After(total + 0.15, function()
        if myToken == Player.token and Player.current == cur then
            Player.token = Player.token + 1
            Player.current = nil
            Player:ReleaseBgSound(false)
            Director("OnNarrationStop", cur, "completed")
            NotifyFinished(cur, "completed")
        end
    end)
    return true
end

function Player:Start(item, queuedCount)
    self:Stop("interrupted", true)

    local cur = {
        nodeId = item.nodeId,
        scriptId = item.scriptId,
        triggerType = item.triggerType,
        locale = item.locale or (AN.GetEffectiveLocale and AN.GetEffectiveLocale()) or "zhCN",
        arcId = item.arcId,
        chapterId = item.chapterId,
        title = item.title,
        text = item.text,
        segments = AN.SplitSentences(item.text),
        index = 0,
        kind = "tts",
        voicePack = nil,
        startedAt = GetTime(),
    }
    self.current = cur
    self.lastItem = cur

    local audio, packId = AN.Registry:ResolveAudio(item.scriptId, cur.locale)
    cur.voicePack = packId or "native_tts"
    local estTotal = (audio and audio.dur and audio.dur > 0) and audio.dur or EstimateSeconds(cur.text, cur.locale)
    cur.duration = estTotal

    local mode = (AN.db and AN.db.mode) or "auto"
    if mode ~= "tts" and audio and StartAudio(cur, audio, queuedCount) then
        return true
    end
    if mode == "audio" then
        AN.Print((AN.L and AN.L.NO_AUDIO_FMT) or "Voice audio not found: %s", item.scriptId)
        self.current = nil
        NotifyFinished(cur, "skipped")
        return false
    end

    cur.kind = "tts"
    cur.voicePack = "native_tts"
    self:AcquireBgSound()
    UI("OnStart", cur, queuedCount, estTotal)
    Director("OnNarrationStart", cur, estTotal)
    self.token = self.token + 1
    AdvanceTTSSegment(self.token)
    return true
end

function Player:Stop(finalState, silent)
    self.token = self.token + 1
    StopTTS()
    local prev = self.current
    if prev and prev.handle and StopSound then
        pcall(StopSound, prev.handle)
    end
    self.current = nil
    self:ReleaseBgSound(false)
    if prev then
        Director("OnNarrationStop", prev, finalState or "interrupted")
    end
    if prev and not silent then
        NotifyFinished(prev, finalState or "interrupted")
    end
end

function Player:OnTTSEvent(event)
    if event == "VOICE_CHAT_TTS_PLAYBACK_STARTED" then
        self.stats.ttsStarted = self.stats.ttsStarted + 1
    elseif event == "VOICE_CHAT_TTS_PLAYBACK_FINISHED" or event == "VOICE_CHAT_TTS_PLAYBACK_FAILED" then
        if event == "VOICE_CHAT_TTS_PLAYBACK_FAILED" then
            self.stats.ttsFailed = self.stats.ttsFailed + 1
        else
            self.stats.ttsFinished = self.stats.ttsFinished + 1
        end
        local cur = self.current
        if cur and cur.kind == "tts" and cur.segStarted and GetTime() - cur.segStarted > 0.3 then
            AdvanceTTSSegment(self.token)
        end
    end
end

function Player:IsPlaying()
    return self.current ~= nil
end

function Player:GetCurrentOrLast()
    return self.current or self.lastItem
end
