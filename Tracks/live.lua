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
-- Cada patron (p1, p2...) tiene su propia pista y su propia cadena de
-- bloques, con la duracion de su patron (totalBeats).
--
-- STATES[nombre] = {
--     name, pattern, signature, track,
--     chain_start_qn, -- donde empezo la cadena actual de bloques
--     next_qn,        -- donde empezara el proximo bloque a crear
--     last_item,      -- ultimo bloque creado (el que va por delante)
--     last_start_qn,  -- donde empieza ese ultimo bloque
-- }

local STATES     = {}
local STATE_LIST = {}   -- mismo contenido, en orden, para recorrerlo

local sourceFile        = nil
local lastContentRead   = nil
local lastCheckTime     = 0
local missingReported   = false
local wasPlaying        = false


-- ==========================================================
-- COMPILACION: texto -> tokens -> AST -> patrones
-- ==========================================================

local function compileSource(code)

    -- compilacion musical.
    local compiled = {}
    local lineNum = 0

    for line in code:gmatch("[^\r\n]+") do
        lineNum = lineNum + 1
        local ast = Command_Parser.parse_cmd(line)

        if not ast then
            error("Error de sintaxis en la linea " .. lineNum .. ": " .. line)
        else
            reaper.ShowConsoleMsg("El comando " .. line .. " ha sido correctamente parseado\n")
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
-- RECARGA EN CALIENTE
-- ==========================================================

-- El bloque que va por delante se escribio con el codigo viejo. Si
-- todavia no ha empezado a sonar, se borra y la cadena vuelve a ese punto
-- para recrearlo con el codigo nuevo.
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

        -- Solo se toca la pista de un patron si su contenido cambio.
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

-- Se ejecuta solo cuando pulsas "Evaluar" o Ctrl+Enter en la GUI
local function evaluateFromGUI(code)
    local ok, result = pcall(compileSource, code)
    if not ok then
        return false, result
    end
    applyCompiled(result)
    return true
end


-- ==========================================================
-- BUCLE PRINCIPAL
-- ==========================================================

local function loop()

    local playing = timeline.isPlaying()

    -- Al dar a Play: si pausamos y reanudamos dentro del tramo ya generado,
    -- conservamos next_qn para continuar justo al final del ultimo bloque
    -- sin desfasar la rejilla ni dejar huecos. Solo reiniciamos si el cursor
    -- se movio fuera de ese rango o si se borraron los items a mano.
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

            -- Primer bloque (p. ej. si se evalua un patron estando ya en Play).
            if state.next_qn == nil then
                state.chain_start_qn = posQN
                state.next_qn        = posQN
            end

            -- Si el cursor salto hacia delante manualmente en mitad de la reproduccion.
            if state.next_qn < posQN then
                state.chain_start_qn = posQN
                state.next_qn        = posQN
            end

            -- Cada pista mantiene un bloque por delante del cursor.
            while posQN + length > state.next_qn do

                state.track = timeline.getTrack(state.name, state.track)

                local item = timeline.createBlock(state.track, state.pattern, state.next_qn)

                if item then
                    state.last_item     = item
                    state.last_start_qn = state.next_qn
                end

                state.next_qn = state.next_qn + length

            end

        end

    end

    local windowOpen = gui.draw(evaluateFromGUI)
    if windowOpen then
        reaper.defer(loop)
    end

end


-- ==========================================================
-- API PUBLICA
-- ==========================================================

function Live.start(path)

    sourceFile = path

    reaper.ShowConsoleMsg("=== LIVE CODING LISTO: edita el archivo y dale a Play ===\n")

    loop()

end

return Live