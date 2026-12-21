-- live.lua
--
-- Motor en vivo. Decide CUANDO se escribe: vigila el archivo de codigo,
-- lo compila, y mientras suena Play mantiene cada patron un bloque por
-- delante del cursor. El COMO (pistas, items, notas) lo hace timeline.lua.

local TrackManager = require("Tracks.TrackManager")
local timeline = require("Tracks.timeline")
local Command_Parser = require("Parsing.CommandParser")

local Live = {}

-- Cada cuantos segundos se comprueba si el archivo ha cambiado.
local CHECK_INTERVAL = 0.25


-- ==========================================================
-- ESTADO
-- ==========================================================
--
-- STATES[nombre] = {
--     name, pattern, signature, track, synth,
--     chain_start_qn, -- donde empezo la cadena actual de bloques
--     next_qn,        -- donde empezara el proximo bloque a crear
--     last_item,      -- ultimo bloque creado (el que va por delante)
--     last_start_qn,  -- donde empieza ese ultimo bloque
-- }

local STATES     = {}
local STATE_LIST = {}

local sourceFile        = nil
local lastContentRead   = nil
local lastCheckTime     = 0
local missingReported   = false
local wasPlaying        = false


-- ==========================================================
-- COMPILACION: texto -> tokens -> AST -> patrones
-- ==========================================================

local function compileSource(code)

    local compiled = {}
    local lineNum = 0

    if code:match("^%s*$") then
        return compiled
    end

    for line in code:gmatch("[^\r\n]+") do
        lineNum = lineNum + 1
        local ast = Command_Parser.parse_cmd(line)

        if not ast then
            error("Error de sintaxis en la linea " .. lineNum .. ": " .. line)
            end

        local pattern = TrackManager.parse_ast(ast)

        if pattern.totalBeats > 0 then
            table.insert(compiled, pattern)
        end
    end

    if #compiled == 0 then
        error("Ningun patron tiene eventos")
    end

    return compiled
end

-- Texto que resume el contenido de un patron, para saber si cambio.
local function signature(pattern)

    local parts = { tostring(pattern.totalBeats) }

    for _, event in ipairs(pattern.events) do

        local notes = event.notes and table.concat(event.notes, "+") or "-"

        table.insert(parts,
            event.type .. ":" .. notes
            .. ":" .. tostring(event.startBeat)
            .. ":" .. tostring(event.duration)
        )

    end

    return table.concat(parts, "|")

end


-- ==========================================================
-- RECARGA EN CALIENTE Y SYNTHS
-- ==========================================================

local function syncSynth(state)
    local desired = state.pattern and state.pattern.synth
    if not desired then
        state.synth = nil
        return
    end

    local track = timeline.getTrack(state.name, state.track)
    if track ~= state.track or state.synth ~= desired then
        state.track = track
        timeline.setSynth(state.track, desired)
        state.synth = desired
    end
end

local function discardPending(state)

    if not timeline.isItemValid(state.last_item) then
        return
    end

    if state.last_start_qn and state.last_start_qn > timeline.getPlayPositionQN() then

        timeline.deleteItem(state.last_item)

        state.next_qn   = state.last_start_qn
        state.last_item = nil

    end

end

local function applyCompiled(compiled)

    local seen = {}

    for _, pattern in ipairs(compiled) do
        seen[pattern.name] = true
        local state = STATES[pattern.name]
        if not state then
            state = { name = pattern.name }
            STATES[pattern.name] = state
            table.insert(STATE_LIST, state)
        end
        state.pattern = pattern

        -- Aplica o cambia el instrumento inmediatamente en la pista
        syncSynth(state)

        -- Solo se toca la pista de un patron si su contenido MIDI cambio.
        local newSignature = signature(pattern)

        if state.signature ~= newSignature then
            state.signature = newSignature
            discardPending(state)
        end
    end

    -- Patrones que ya no estan en el archivo: se dejan de generar.
    for i = #STATE_LIST, 1, -1 do
        local state = STATE_LIST[i]
        if not seen[state.name] then
            discardPending(state)
            STATES[state.name] = nil
            table.remove(STATE_LIST, i)
        end
    end
end

local gui = require("GUI.Gui")

local function evaluateFromGUI(code)
    local ok, result = pcall(compileSource, code)
    if not ok then
        return false, result
    end
    applyCompiled(result)
    return true
end

-- ==========================================================
-- COMPAS Y BPM
-- ==========================================================

local function setProjectTimeSig(num, denom)
    reaper.Undo_BeginBlock()
    -- Mirar si existe marcador para crearlo o actualizarlo
    local idx = reaper.FindTempoTimeSigMarker(0, 0)
    if idx >= 0 then
        local _, timepos, measurepos, beatpos, bpm, _, _, linear =
            reaper.GetTempoTimeSigMarker(0, idx)
        reaper.SetTempoTimeSigMarker(0, idx, timepos, measurepos, beatpos, bpm, num, denom, linear)
    else
        local bpm = reaper.Master_GetTempo()
        reaper.SetTempoTimeSigMarker(0, -1, 0, -1, -1, bpm, num, denom, false)
    end

    reaper.UpdateTimeline()
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Cambiar compas", -1)
end

local function setProjectBpm(newBpm)
    reaper.Undo_BeginBlock()
    -- Mirar si existe marcador para crearlo u actualizarlo
    local idx = reaper.FindTempoTimeSigMarker(0, 0)
    if idx >= 0 then
        local _, timepos, measurepos, beatpos, _, num, denom, linear =
            reaper.GetTempoTimeSigMarker(0, idx)
        reaper.SetTempoTimeSigMarker(0, idx, timepos, measurepos, beatpos, newBpm, num, denom, linear)
    else
        reaper.SetCurrentBPM(0, newBpm, false)
    end

    reaper.UpdateTimeline()
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Cambiar BPM", -1)
end


-- ==========================================================
-- BUCLE PRINCIPAL
-- ==========================================================

local function loop()

    local playing = timeline.isPlaying()

    if playing and not wasPlaying then
        local posQN = timeline.getPlayPositionQN()
        for _, state in ipairs(STATE_LIST) do
            local itemDeleted = state.last_item ~= nil and not timeline.isItemValid(state.last_item)
            if state.next_qn == nil
               or state.chain_start_qn == nil
               or itemDeleted
               or posQN < state.chain_start_qn - 0.001
               or posQN > state.next_qn + 0.001 then
                state.chain_start_qn = posQN
                state.next_qn        = posQN
            end
        end
    end

    wasPlaying = playing

    if playing then

        local posQN = timeline.getPlayPositionQN()

        for _, state in ipairs(STATE_LIST) do

            local length = state.pattern.totalBeats

            if state.next_qn == nil then
                state.chain_start_qn = posQN
                state.next_qn        = posQN
            end

            if state.next_qn < posQN then
                state.chain_start_qn = posQN
                state.next_qn        = posQN
            end

            while posQN + length > state.next_qn do

                state.track = timeline.getTrack(state.name, state.track)
                syncSynth(state)

                local item = timeline.createBlock(state.track, state.pattern, state.next_qn)

                if item then
                    state.last_item     = item
                    state.last_start_qn = state.next_qn
                end

                state.next_qn = state.next_qn + length

            end

        end

    end

    local num, denom = reaper.TimeMap_GetTimeSigAtTime(0, 0)
    local bpm        = reaper.Master_GetTempo()
    local windowOpen = gui.draw(evaluateFromGUI, num, denom, bpm, setProjectTimeSig, setProjectBpm)
    if windowOpen then
        reaper.defer(loop)
    end

end


-- ==========================================================
-- API PUBLICA
-- ==========================================================

function Live.start(path)

    sourceFile = path

    loop()

end

-- Para los tests de integración
Live.evaluateFromGUI = evaluateFromGUI
Live.loop = loop
Live.setProjectTimeSig = setProjectTimeSig
Live.setProjectBpm = setProjectBpm

return Live