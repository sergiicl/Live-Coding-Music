-- Tracks/Synths.lua
-- Plantillas de instrumentos nativos de REAPER (ReaSynth).
-- Si en el futuro quieres usar un VST o un .RfxChain, cambia el campo `plugin`.

local Synths = {}

local PRESETS = {
    bass = {
        plugin = "ReaSynth",
        params = {
            ["attack"]         = 0.005,
            ["decay"]          = 0.25,
            ["sustain"]        = 0.75,
            ["release"]        = 0.04,
            ["square mix"]     = 0.65,
            ["saw mix"]        = 0.35,
            ["triangle mix"]   = 0.0,
            ["extra sine mix"] = 0.80,
            ["volume"]         = 0.70,
        }
    },
    lead = {
        plugin = "ReaSynth",
        params = {
            ["attack"]         = 0.01,
            ["decay"]          = 0.20,
            ["sustain"]        = 0.85,
            ["release"]        = 0.08,
            ["square mix"]     = 0.25,
            ["saw mix"]        = 0.85,
            ["triangle mix"]   = 0.0,
            ["extra sine mix"] = 0.0,
            ["volume"]         = 0.65,
        }
    },
    pad = {
        plugin = "ReaSynth",
        params = {
            ["attack"]         = 0.35,
            ["decay"]          = 0.40,
            ["sustain"]        = 0.85,
            ["release"]        = 0.35,
            ["square mix"]     = 0.0,
            ["saw mix"]        = 0.15,
            ["triangle mix"]   = 0.75,
            ["extra sine mix"] = 0.60,
            ["volume"]         = 0.60,
        }
    },
    pluck = {
        plugin = "ReaSynth",
        params = {
            ["attack"]         = 0.0,
            ["decay"]          = 0.12,
            ["sustain"]        = 0.15,
            ["release"]        = 0.03,
            ["square mix"]     = 0.60,
            ["saw mix"]        = 0.45,
            ["triangle mix"]   = 0.20,
            ["extra sine mix"] = 0.0,
            ["volume"]         = 0.70,
        }
    },
    bell = {
        plugin = "ReaSynth",
        params = {
            ["attack"]         = 0.0,
            ["decay"]          = 0.45,
            ["sustain"]        = 0.05,
            ["release"]        = 0.30,
            ["square mix"]     = 0.0,
            ["saw mix"]        = 0.0,
            ["triangle mix"]   = 0.35,
            ["extra sine mix"] = 0.90,
            ["volume"]         = 0.70,
        }
    },
}

function Synths.exists(name)
    if type(name) ~= "string" then return false end
    return PRESETS[string.lower(name)] ~= nil
end

function Synths.listNames()
    local names = {}
    for k in pairs(PRESETS) do
        table.insert(names, k)
    end
    table.sort(names)
    return table.concat(names, ", ")
end

-- Reemplaza los FX de la pista por la plantilla elegida
function Synths.applyToTrack(track, name)
    local preset = PRESETS[string.lower(name)]
    if not preset then return false end

    -- Limpia FX anteriores para no apilar instrumentos al cambiar en vivo
    while reaper.TrackFX_GetCount(track) > 0 do
        reaper.TrackFX_Delete(track, 0)
    end

    local fxIdx = reaper.TrackFX_AddByName(track, preset.plugin, false, -1)
    if fxIdx < 0 then
        return false
    end

    if preset.params then
        local numParams = reaper.TrackFX_GetNumParams(track, fxIdx)
        for i = 0, numParams - 1 do
            local ok, paramName = reaper.TrackFX_GetParamName(track, fxIdx, i)
            if ok and paramName then
                local val = preset.params[string.lower(paramName)]
                if val ~= nil then
                    reaper.TrackFX_SetParamNormalized(track, fxIdx, i, val)
                end
            end
        end
    end

    return true
end

return Synths