-- Tests Integración para timeline.lua
package.path = "./?.lua;./Parsing/?.lua;./Tracks/?.lua;./Libs/?.lua;" .. package.path

local lu = require("Libs.luaunit")

-- ============ SIMULACIÓN API DE REAPER PARA LOS TESTS ================
local function resetReaperMock()
    reaper = {
        _tracks = {},
        _bpm = 120,
        _ppq = 960
    }

    function reaper.Undo_BeginBlock() end
    function reaper.Undo_EndBlock() end
    function reaper.UpdateArrange() end
    function reaper.UpdateItemInProject(_) end

    function reaper.CountTracks(_)
        return #reaper._tracks
    end

    function reaper.GetTrack(_, idx)
        return reaper._tracks[idx + 1]
    end

    function reaper.InsertTrackAtIndex(idx, _)
        local tr = { name = "", fx = {}, items = {} }
        table.insert(reaper._tracks, idx + 1, tr)
    end

    function reaper.GetSetMediaTrackInfo_String(tr, parm, str, set)
        if parm == "P_NAME" then
            if set then
                tr.name = str
                return true, tr.name
            end
            return true, tr.name
        end
        return false, ""
    end

    -- Gestión de FX (Synths)
    function reaper.TrackFX_GetCount(tr)
        return #tr.fx
    end

    function reaper.TrackFX_Delete(tr, idx)
        table.remove(tr.fx, idx + 1)
        return true
    end

    function reaper.TrackFX_AddByName(tr, fxname, _, _)
        table.insert(tr.fx, {
            name = fxname,
            params = {},
            paramNames = {
                "Attack", "Decay", "Sustain", "Release",
                "Square mix", "Saw mix", "Triangle mix",
                "Extra sine mix", "Volume"
            }
        })
        return #tr.fx - 1
    end

    function reaper.TrackFX_GetNumParams(tr, fxIdx)
        return #tr.fx[fxIdx + 1].paramNames
    end

    function reaper.TrackFX_GetParamName(tr, fxIdx, paramIdx)
        local fx = tr.fx[fxIdx + 1]
        if not fx or not fx.paramNames[paramIdx + 1] then
            return false, ""
        end
        return true, fx.paramNames[paramIdx + 1]
    end

    function reaper.TrackFX_SetParamNormalized(tr, fxIdx, paramIdx, val)
        if tr.fx[fxIdx + 1] then
            tr.fx[fxIdx + 1].params[paramIdx] = val
            return true
        end
        return false
    end

    -- Gestión de ítems y tiempos (120 BPM -> 1 negra = 0.5 segundos = 960 PPQ)
    function reaper.TimeMap2_QNToTime(_, qn)
        return qn * (60 / reaper._bpm)
    end

    function reaper.TimeMap2_beatsToTime(_, beats, _)
        return beats * (60 / reaper._bpm)
    end

    function reaper.MIDI_GetPPQPosFromProjTime(_, projtime)
        local beats = projtime / (60 / reaper._bpm)
        return math.floor(beats * reaper._ppq + 0.5)
    end

    function reaper.MIDI_GetPPQPosFromProjQN(_, qn)
        return qn * reaper._ppq
    end

    function reaper.CountTrackMediaItems(tr)
        return #tr.items
    end

    function reaper.GetTrackMediaItem(tr, idx)
        return tr.items[idx + 1]
    end

    function reaper.DeleteTrackMediaItem(tr, targetItem)
        for i, item in ipairs(tr.items) do
            if item == targetItem then
                table.remove(tr.items, i)
                return true
            end
        end
        return false
    end

    function reaper.CreateNewMIDIItemInProj(tr, starttime, endtime, qnIn)
        local startSec = qnIn and reaper.TimeMap2_QNToTime(0, starttime) or starttime
        local endSec   = qnIn and reaper.TimeMap2_QNToTime(0, endtime) or endtime
        local item = {
            track = tr,
            position = startSec,
            length = endSec - startSec,
            take = { notes = {}, sorted = false }
        }
        table.insert(tr.items, item)
        return item
    end

    function reaper.GetMediaItemInfo_Value(item, parm)
        if parm == "D_POSITION" then return item.position end
        if parm == "D_LENGTH" then return item.length end
        return 0
    end

    function reaper.SetMediaItemInfo_Value(item, parm, val)
        if parm == "D_POSITION" then item.position = val end
        if parm == "D_LENGTH" then item.length = val end
        return true
    end

    function reaper.GetActiveTake(item)
        return item.take
    end

    function reaper.MIDI_InsertNote(take, _, _, startppq, endppq, chan, pitch, vel, _)
        table.insert(take.notes, {
            startppq = startppq,
            endppq = endppq,
            chan = chan,
            pitch = pitch,
            vel = vel
        })
        return true
    end

    function reaper.MIDI_Sort(take)
        take.sorted = true
    end

    function reaper.MIDI_CountEvts(take)
        return #take.notes, 0, 0
    end
end

resetReaperMock()

local CommandParser = require("Parsing.CommandParser")
local TrackManager  = require("Tracks.TrackManager")
local Synths        = require("Tracks.synths")
local Timeline      = require("Tracks.timeline")

-- =================== TESTS DE INTEGRACIÓN ========================
TestsTimeline = {}

function TestsTimeline:setUp()
    resetReaperMock()
end

-- 1. Crea una pista nueva y la reutiliza
function TestsTimeline:testCreacionYReutilizacionDePista()
    local tr1 = Timeline.getTrack("bajo")
    lu.assertEquals(reaper.CountTracks(0), 1)
    lu.assertEquals(tr1.name, "bajo")

    local tr2 = Timeline.getTrack("bajo")
    lu.assertEquals(reaper.CountTracks(0), 1)
    lu.assertEquals(tr1, tr2)
end

-- 2. Integración con Synths: aplica preset y reemplaza FX sin apilarlos
function TestsTimeline:testIntegracionSynthsNoApilaInstrumentos()
    local tr = Timeline.getTrack("lead_track")

    Synths.applyToTrack(tr, "bass")
    lu.assertEquals(reaper.TrackFX_GetCount(tr), 1)
    lu.assertEquals(tr.fx[1].name, "ReaSynth")

    -- Cambiar de instrumento en vivo debe borrar el FX anterior antes de añadir el nuevo
    Synths.applyToTrack(tr, "lead")
    lu.assertEquals(reaper.TrackFX_GetCount(tr), 1)
    lu.assertEquals(tr.fx[1].name, "ReaSynth")
    lu.assertEquals(tr.fx[1].params[5], 0.85)
end

-- 3. Flujo completo: Parser -> TrackManager -> Timeline
function TestsTimeline:testFlujoCompletoNotasYAcordesEnTimeline()
    local ast = CommandParser.parse_cmd("p1 = N(c4, [e4, g4]).dur(1).synth(pad)")
    local pattern = TrackManager.parse_ast(ast)

    local tr = Timeline.getTrack(pattern.name)
    Timeline.setSynth(tr, pattern.synth)
    local item = Timeline.createBlock(tr, pattern, 0)
    lu.assertNotNil(item)

    local take = reaper.GetActiveTake(item)
    lu.assertEquals(#take.notes, 3)
    lu.assertEquals(take.notes[1].pitch, 60)
    lu.assertEquals(take.notes[1].startppq, 0)
    lu.assertEquals(take.notes[2].pitch, 64)
    lu.assertEquals(take.notes[2].startppq, 960)
    lu.assertEquals(take.notes[3].pitch, 67)
    lu.assertEquals(take.notes[3].startppq, 960)
    lu.assertEquals(tr.fx[1].name, "ReaSynth")
end

-- 4. Los silencios avanzan el tiempo sin insertar notas MIDI
function TestsTimeline:testSilenciosAvanzanTiempoSinInsertarNotas()
    local ast = CommandParser.parse_cmd("p1 = N(c4, -, e4).dur(1)")
    local pattern = TrackManager.parse_ast(ast)

    local tr = Timeline.getTrack(pattern.name)
    local item = Timeline.createBlock(tr, pattern, 0)

    local take = reaper.GetActiveTake(item)
    lu.assertEquals(#take.notes, 2)
    lu.assertEquals(take.notes[1].pitch, 60)
    lu.assertEquals(take.notes[1].startppq, 0)
    lu.assertEquals(take.notes[2].pitch, 64)
    lu.assertEquals(take.notes[2].startppq, 1920) 
end

-- 5. Prevención de bloques MIDI solapados en el mismo rango
function TestsTimeline:testPrevencionDeBloquesSolapados()
    local tr = Timeline.getTrack("p1")
    local pattern = { totalBeats = 4, events = {} }

    local block1 = Timeline.createBlock(tr, pattern, 0)
    lu.assertNotNil(block1)
    lu.assertEquals(reaper.CountTrackMediaItems(tr), 1)

    -- Intentar crear otro bloque solapado debe ser rechazado
    local block2 = Timeline.createBlock(tr, pattern, 2)
    lu.assertNil(block2)
    lu.assertEquals(reaper.CountTrackMediaItems(tr), 1)
end

-- 6. Progresión romana completa escrita en la línea de tiempo
function TestsTimeline:testProgresionRomanaEnTimeline()
    local ast = CommandParser.parse_cmd("prog = P(i, V).key(c4).mode(minor).dur(2)")
    local pattern = TrackManager.parse_ast(ast)

    local tr = Timeline.getTrack(pattern.name)
    local item = Timeline.createBlock(tr, pattern, 0)

    local take = reaper.GetActiveTake(item)
    lu.assertEquals(#take.notes, 6) -- 3 notas de Cm + 3 notas de G
    lu.assertEquals(take.notes[1].startppq, 0)
    lu.assertEquals(take.notes[4].startppq, 1920) -- Segundo acorde empieza en beat 2
end

os.exit(lu.LuaUnit.run())