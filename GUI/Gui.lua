local Gui = {}

local ctx = reaper.ImGui_CreateContext("Live Coding Music")

local codeBuffer = ""

local statusMsg = "Listo. Pulsa 'Evaluar' o Ctrl+Enter para actualizar."
local isError   = false

-- COMPAS Y BPM
local tsState  = { editing = false, justOpened = false, buf = "4/4", hasErr = false }
local bpmState = { editing = false, justOpened = false, buf = "120", hasErr = false }

local function parseTimeSig(text)
    local nStr, dStr = text:match("^%s*(%d+)%s*/%s*(%d+)%s*$")
    local n, d = tonumber(nStr), tonumber(dStr)
    if not n or not d or math.type(n) ~= "integer" or math.type(d) ~= "integer" then
        return nil, nil, "Formato inválido (usa num/denom, ej. 7/8)"
    end
    if n < 1 or n > 128 then
        return nil, nil, "Numerador fuera de rango (1-128)"
    end
    if d < 1 or d > 64 or (d & (d - 1)) ~= 0 then
        return nil, nil, "Denominador: 1, 2, 4, 8, 16, 32 o 64"
    end
    return n, d, nil
end

local function parseBpm(text)
    local clean = text:gsub(",", ".")
    local val = tonumber(clean)
    if not val then
        return nil, "BPM inválido (ej. 120 o 128.5)"
    end
    if val < 1 or val > 960 then
        return nil, "BPM fuera de rango (1-960)"
    end
    return val, nil
end

local function formatBpm(val)
    if val % 1 == 0 then
        return string.format("%d", math.floor(val))
    end
    return string.format("%.1f", val)
end

local function getBoxWidth(ctx, state, displayLabel, minW)
    local ref = state.editing and state.buf or displayLabel
    return math.max(minW, reaper.ImGui_CalcTextSize(ctx, ref) + 22)
end

local function drawInlineBox(ctx, id, state, displayLabel, editValue, boxW, boxH, extraFlags, onApply)
    if not state.editing then
        reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), 6)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0x2A2A2AFF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x363636FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(),  0x424242FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0xE6E6E6FF)

        if reaper.ImGui_Button(ctx, displayLabel .. "##" .. id, boxW, boxH) then
            state.editing    = true
            state.justOpened = true
            state.buf        = editValue
        end

        reaper.ImGui_PopStyleColor(ctx, 4)
        reaper.ImGui_PopStyleVar(ctx, 1)
    else
        local _, textH = reaper.ImGui_CalcTextSize(ctx, state.buf)
        local padY = math.max(0, (boxH - textH) * 0.5)

        reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), 6)
        reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FramePadding(), 10, padY)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBg(), state.hasErr and 0x4A2626FF or 0x2E2E2EFF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),    0xFFFFFFFF)

        if state.justOpened then
            reaper.ImGui_SetKeyboardFocusHere(ctx)
            state.justOpened = false
        end

        reaper.ImGui_PushItemWidth(ctx, boxW)
        local flags = reaper.ImGui_InputTextFlags_EnterReturnsTrue()
                    | reaper.ImGui_InputTextFlags_AutoSelectAll()
        if extraFlags then flags = flags | extraFlags end
        local submitted, newBuf = reaper.ImGui_InputText(ctx, "##" .. id .. "_edit", state.buf, flags)
        state.buf = newBuf
        reaper.ImGui_PopItemWidth(ctx)

        if submitted then
            local ok, msg = onApply(state.buf)
            if not ok then
                state.hasErr     = true
                state.justOpened = true
                statusMsg        = msg
                isError          = true
            else
                state.hasErr  = false
                state.editing = false
                statusMsg     = msg
                isError       = false
            end
        elseif reaper.ImGui_IsItemDeactivated(ctx) then
            state.editing = false
            state.hasErr  = false
        end

        reaper.ImGui_PopStyleColor(ctx, 2)
        reaper.ImGui_PopStyleVar(ctx, 2)
    end
end

-- Dibuja interfaz. Devuelve true si la ventana sigue abierta. Establece compas y bpm por defecto.
function Gui.draw(onEvaluateCallback, timeSigNum, timeSigDenom, bpm, onChangeTimeSig, onChangeBpm)
    timeSigNum   = timeSigNum   or 4
    timeSigDenom = timeSigDenom or 4
    bpm          = bpm          or 120
    reaper.ImGui_SetNextWindowSize(ctx, 520, 320, reaper.ImGui_Cond_FirstUseEver())
    local visible, open = reaper.ImGui_Begin(ctx, "Live Coding Editor", true)

    if visible then
        -- Botón para evaluar el código
        if reaper.ImGui_Button(ctx, "Evaluar") or
           (reaper.ImGui_IsKeyDown(ctx, reaper.ImGui_Mod_Ctrl()) and
            reaper.ImGui_IsKeyPressed(ctx, reaper.ImGui_Key_Enter())) then
            
            local ok, err = onEvaluateCallback(codeBuffer)
            if ok then
                statusMsg = "Codigo compilado correctamente"
                isError   = false
            else
                statusMsg = tostring(err)
                isError   = true
            end
        end

        -- Botones compás y BPM 
        local tsLabel  = string.format("%d/%d", math.floor(timeSigNum), math.floor(timeSigDenom))
        local bpmRaw   = formatBpm(bpm)
        local bpmLabel = bpmRaw .. " BPM" 
        local boxH   = reaper.ImGui_GetFrameHeight(ctx)
        local gap    = 6
        local tsW    = getBoxWidth(ctx, tsState,  tsLabel,  50)
        local bpmW   = getBoxWidth(ctx, bpmState, bpmLabel, 76)
        local totalW = tsW + gap + bpmW

        reaper.ImGui_SameLine(ctx)
        local availW = reaper.ImGui_GetContentRegionAvail(ctx)
        if availW > totalW then
            reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + availW - totalW)
        end

        drawInlineBox(ctx, "ts_box", tsState, tsLabel, tsLabel, tsW, boxH, nil, function(text)
            local n, d, err = parseTimeSig(text)
            if err then return false, err end
            if onChangeTimeSig then onChangeTimeSig(n, d) end
            return true, string.format("Compás actualizado a %d/%d", n, d)
        end)

        reaper.ImGui_SameLine(ctx, 0, gap)

        drawInlineBox(ctx, "bpm_box", bpmState, bpmLabel, bpmRaw, bpmW, boxH,
            reaper.ImGui_InputTextFlags_CharsDecimal(), function(text)
                local val, err = parseBpm(text)
                if err then return false, err end
                if onChangeBpm then onChangeBpm(val) end
                return true, "BPM actualizado a " .. formatBpm(val)
            end
        )

        reaper.ImGui_Separator(ctx)

        -- Editor de texto multilínea (ocupa todo el espacio menos el pie de estado)
        local _, availH = reaper.ImGui_GetContentRegionAvail(ctx)
        local changed, newText = reaper.ImGui_InputTextMultiline(
            ctx, "##code", codeBuffer, -1, availH - 28
        )
        if changed then
            codeBuffer = newText
        end

        -- Barra de estado / errores semánticos y sintácticos
        if isError then
            reaper.ImGui_TextColored(ctx, 0xFF5555FF, "ERROR: " .. statusMsg)
        else
            reaper.ImGui_TextColored(ctx, 0x55FF55FF, statusMsg)
        end

        reaper.ImGui_End(ctx)
    end

    return open
end

return Gui