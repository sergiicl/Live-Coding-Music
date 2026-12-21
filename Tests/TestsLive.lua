-- Tests de integracion para Live.lua
---@diagnostic disable: duplicate-set-field
package.path = "./?.lua;./Parsing/?.lua;./Tracks/?.lua;./Libs/?.lua;" .. package.path

local lu = require("Libs.luaunit")


-- ======= SIMULACION GUI Y API DE REAPER (Incluye transporte, reloj y defer) ===========
package.loaded["GUI.Gui"] = {
    draw = function() end,
    setError = function() end
}

local function resetReaperMock()
    reaper = {
        _tracks = {},
        _markers = {},
        _bpm = 120,
        _timeSigNum = 4,
        _timeSigDenom = 4,
        _ppq = 960,
        _playState = 1,   -- 1 = Playing, 0 = Stopped
        _playPos = 0.0,   -- Segundos
        _nextTick = nil   -- Callback capturado de reaper.defer
    }

    function reaper.defer(fn)
        reaper._nextTick = fn
    end

    function reaper.GetPlayState()
        return reaper._playState
    end

    function reaper.GetPlayPosition()
        return reaper._playPos
    end

    function reaper.TimeMap_GetTimeSigAtTime(_, _)
        return reaper._timeSigNum, reaper._timeSigDenom
    end

    function reaper.Master_GetTempo()
        return reaper._bpm
    end

    function reaper.FindTempoTimeSigMarker(_, timepos)
        for i, marker in ipairs(reaper._markers) do
            if marker.timepos == timepos then return i - 1 end
        end
        return -1
    end

    function reaper.GetTempoTimeSigMarker(_, idx)
        local marker = reaper._markers[idx + 1]
        if not marker then return false end
        return true, marker.timepos, marker.measurepos, marker.beatpos,
            marker.bpm, marker.num, marker.denom, marker.linear
    end

    function reaper.SetTempoTimeSigMarker(_, idx, timepos, measurepos, beatpos, bpm, num, denom, linear)
        local marker = {
            timepos = timepos,
            measurepos = measurepos,
            beatpos = beatpos,
            bpm = bpm,
            num = num,
            denom = denom,
            linear = linear
        }
        if idx < 0 then
            table.insert(reaper._markers, marker)
        else
            reaper._markers[idx + 1] = marker
        end
        reaper._bpm = bpm
        reaper._timeSigNum = num
        reaper._timeSigDenom = denom
        return true
    end

    function reaper.SetCurrentBPM(_, bpm, _)
        reaper._bpm = bpm
        return true
    end

    -- Conversión tiempo 
    function reaper.TimeMap2_QNToTime(_, qn)
        return qn * (60 / reaper._bpm)
    end

    function reaper.TimeMap2_timeToQN(_, sec)
        return sec / (60 / reaper._bpm)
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

    function reaper.Undo_BeginBlock() end
    function reaper.Undo_EndBlock() end
    function reaper.UpdateTimeline() end
    function reaper.UpdateArrange() end
    function reaper.UpdateItemInProject(_) end
    function reaper.ShowConsoleMsg(_) end

    function reaper.ValidatePtr(ptr, typeName)
        if typeName == "MediaTrack*" then
            for _, track in ipairs(reaper._tracks) do
                if track == ptr then return true end
            end
        elseif typeName == "MediaItem*" then
            for _, track in ipairs(reaper._tracks) do
                for _, item in ipairs(track.items) do
                    if item == ptr then return true end
                end
            end
        end
        return false
    end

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

    function reaper.TrackFX_GetCount(tr) return #tr.fx end
    function reaper.TrackFX_Delete(tr, idx) table.remove(tr.fx, idx + 1) return true end
    function reaper.TrackFX_AddByName(tr, fxname)
        table.insert(tr.fx, { name = fxname, params = {}, paramNames = { "Volume" } })
        return #tr.fx - 1
    end
    function reaper.TrackFX_GetNumParams(tr, fxIdx) return #tr.fx[fxIdx + 1].paramNames end
    function reaper.TrackFX_GetParamName(tr, fxIdx, paramIdx)
        local name = tr.fx[fxIdx + 1].paramNames[paramIdx + 1]
        return name ~= nil, name or ""
    end
    function reaper.TrackFX_SetParamNormalized(tr, fxIdx, paramIdx, val)
        tr.fx[fxIdx + 1].params[paramIdx] = val
        return true
    end

    function reaper.CountTrackMediaItems(tr) return #tr.items end
    function reaper.GetTrackMediaItem(tr, idx) return tr.items[idx + 1] end
    function reaper.DeleteTrackMediaItem(tr, targetItem)
        for i, item in ipairs(tr.items) do
            if item == targetItem then
                table.remove(tr.items, i)
                return true
            end
        end
        return false
    end
    function reaper.GetMediaItemTrack(item) return item.track end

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

    function reaper.GetActiveTake(item) return item.take end
    function reaper.MIDI_InsertNote(take, _, _, startppq, endppq, chan, pitch, vel)
        table.insert(take.notes, { startppq = startppq, endppq = endppq, pitch = pitch, vel = vel })
        return true
    end
    function reaper.MIDI_Sort(take) take.sorted = true end
end

resetReaperMock()

local Live = require("Tracks.live")
local Timeline = require("Tracks.timeline")

-- =================== TESTS DE INTEGRACIÓN PARA LIVE.LUA ========================
TestsLive = {}

function TestsLive:setUp()
    resetReaperMock()
    -- Limpia el estado activo entre tests
    Live.evaluateFromGUI("")
end

-- 1. Evaluación multilínea válida
function TestsLive:testEvaluacionMultilineaValida()
    local code = [[
p1 = N(c4, e4, g4).dur(1).synth(lead)
p2 = P(i, V).key(c4).mode(minor).dur(2).synth(bass)
]]
    local ok, err = Live.evaluateFromGUI(code)
    lu.assertTrue(ok)
    lu.assertNil(err)
end

-- 2. Reporte exacto de línea con error de sintaxis
function TestsLive:testReporteLineaConErrorSintaxis()
    local code = "p1 = N(c4)\np2 = N(I, IV)\np3 = N(g4)"
    local ok, err = Live.evaluateFromGUI(code)

    lu.assertFalse(ok)
    lu.assertStrContains(err, "2")
end

-- 3. Propagación de error semántico (duración inválida)
function TestsLive:testPropagacionErrorSemantico()
    local code = "p1 = N(c4, d4).dur(0.3)"
    local ok, err = Live.evaluateFromGUI(code)

    lu.assertFalse(ok)
    lu.assertStrContains(err, "0.25")
end

-- 4. Resiliencia en directo: un error nuevo no detiene lo que ya suena
function TestsLive:testResilienciaAnteErroresEnDirecto()
    local ok1 = Live.evaluateFromGUI("p1 = N(c4, e4).dur(2)")
    lu.assertTrue(ok1)

    -- Simulamos un tick de reproducción para que p1 cree su primer bloque
    if Live.loop then Live.loop() end
    local tr = Timeline.getTrack("p1")
    local itemsAntes = reaper.CountTrackMediaItems(tr)
    lu.assertTrue(itemsAntes >= 1)

    -- Evaluamos código roto: debe fallar pero conservar p1 intacto
    local ok2, err = Live.evaluateFromGUI("p1 = N(c4\np2 = ???")
    lu.assertFalse(ok2)
    lu.assertNotNil(err)
    lu.assertEquals(reaper.CountTrackMediaItems(tr), itemsAntes)
end

-- 5. Optimización por firma: reevaluar lo mismo no recrea bloques
function TestsLive:testReevaluarMismoCodigoConservaBloques()
    local code = "p1 = N(c4, g4).dur(2)"
    Live.evaluateFromGUI(code)
    if Live.loop then Live.loop() end

    local tr = Timeline.getTrack("p1")
    local primerItem = reaper.GetTrackMediaItem(tr, 0)
    lu.assertNotNil(primerItem)

    -- Reevaluamos exactamente el mismo código sin cambios
    Live.evaluateFromGUI(code)
    lu.assertEquals(reaper.GetTrackMediaItem(tr, 0), primerItem)
end

-- 6. Recarga sin cortes: descarta bloques futuros al editar
function TestsLive:testRecargaEnCalienteDescartaBloquesFuturos()
    Live.evaluateFromGUI("p1 = N(c4, d4).dur(2)") -- Bloque de 4 negras
    if Live.loop then Live.loop() end

    -- Avanza cursos para programar el siguiente bloque (beat 4..8)
    reaper._playPos = 1.5
    if Live.loop then Live.loop() end

    local tr = Timeline.getTrack("p1")
    lu.assertEquals(reaper.CountTrackMediaItems(tr), 2)

    -- Editamos el patrón en el beat 3: el bloque actual (0..4) sigue, el futuro (4..8) se reemplaza
    Live.evaluateFromGUI("p1 = N(g4, a4).dur(2)")
    if Live.loop then Live.loop() end

    local segundoBloque = reaper.GetTrackMediaItem(tr, 1)
    lu.assertNotNil(segundoBloque)
    lu.assertEquals(reaper.GetActiveTake(segundoBloque).notes[1].pitch, 67) -- g4 = 67
end

-- 7. Eliminación de patrones borrados del editor
function TestsLive:testEliminacionPatronesBorradosDelEditor()
    Live.evaluateFromGUI("p1 = N(c4).dur(2)\np2 = N(g4).dur(2)")
    if Live.loop then Live.loop() end

    -- Borramos p2 del editor y reevaluamos solo p1
    Live.evaluateFromGUI("p1 = N(c4).dur(2)")
    reaper._playPos = 0.8
    if Live.loop then Live.loop() end

    local tr2 = Timeline.getTrack("p2")
    -- p2 no debe recibir nuevos bloques futuros
    lu.assertEquals(reaper.CountTrackMediaItems(tr2), 1)
end

-- 8. Evaluación con editor vacío o solo espacios
function TestsLive:testEvaluacionEditorVacio()
    Live.evaluateFromGUI("p1 = N(c4).dur(2)")
    local ok, err = Live.evaluateFromGUI("   \n   ")
    lu.assertTrue(ok)
    lu.assertNil(err)
end

-- 9. Planificación anticipada (lookahead) al avanzar el reloj en Play
function TestsLive:testPlanificacionAnticipadaEnPlay()
    Live.evaluateFromGUI("p1 = N(c4, e4).dur(2)") -- totalBeats = 4 (2.0 segundos a 120 BPM)
    if Live.loop then Live.loop() end

    local tr = Timeline.getTrack("p1")
    lu.assertEquals(reaper.CountTrackMediaItems(tr), 1)

    -- Avanzamos cerca del final del primer bloque (1.8s = beat 3.6)
    reaper._playPos = 1.8
    if Live.loop then Live.loop() end

    -- Debe haber programado ya el segundo bloque (beats 4 a 8)
    lu.assertEquals(reaper.CountTrackMediaItems(tr), 2)
end

-- 10. Inactividad cuando REAPER está en Stop
function TestsLive:testInactividadCuandoTransporteDetenido()
    reaper._playState = 0 -- Stop
    Live.evaluateFromGUI("p1 = N(c4).dur(4)")
    if Live.loop then Live.loop() end

    -- La pista puede crearse, pero no debe insertarse ningún ítem MIDI mientras está parado
    local tr = Timeline.getTrack("p1")
    lu.assertEquals(reaper.CountTrackMediaItems(tr), 0)
end

-- 11. Cambiar compás cambiando el denominador sin marcador previo (ej. 4/4 -> 7/8)
function TestsLive:testCambiarCompasSinMarcadorPrevio()
    reaper._bpm = 135
    Live.setProjectTimeSig(7, 8)

    lu.assertEquals(#reaper._markers, 1)
    lu.assertEquals(reaper._markers[1].num, 7)
    lu.assertEquals(reaper._markers[1].denom, 8)
    lu.assertEquals(reaper._markers[1].bpm, 135)
    lu.assertEquals(reaper._markers[1].timepos, 0)
end

-- 12. Cambiar compás con marcador existente actualiza sin duplicar ni perder BPM/flags
function TestsLive:testCambiarCompasConservaBpmYFlags()
    reaper._markers = {
        { timepos = 0, measurepos = 0, beatpos = 0, bpm = 140, num = 4, denom = 4, linear = true }
    }
    Live.setProjectTimeSig(3, 4)

    lu.assertEquals(#reaper._markers, 1)
    lu.assertEquals(reaper._markers[1].num, 3)
    lu.assertEquals(reaper._markers[1].denom, 4)
    lu.assertEquals(reaper._markers[1].bpm, 140)
    lu.assertTrue(reaper._markers[1].linear)
end

-- 13. Cambiar BPM sin marcador previo modifica el tempo sin crear marcador
function TestsLive:testCambiarBpmSinMarcadorPrevio()
    Live.setProjectBpm(95.5)

    lu.assertEquals(reaper._bpm, 95.5)
    lu.assertEquals(#reaper._markers, 0)
end

-- 14. Cambiar BPM con marcador existente conserva el compás
function TestsLive:testCambiarBpmConservaCompasExistente()
    reaper._markers = {
        { timepos = 0, measurepos = 0, beatpos = 0, bpm = 120, num = 7, denom = 8, linear = false }
    }
    Live.setProjectBpm(150)

    lu.assertEquals(#reaper._markers, 1)
    lu.assertEquals(reaper._markers[1].bpm, 150)
    lu.assertEquals(reaper._markers[1].num, 7)
    lu.assertEquals(reaper._markers[1].denom, 8)
end

-- 15. Sincronización bidireccional: loop pasa el compás y BPM reales a la GUI
function TestsLive:testLoopSincronizaCompasYBpmConGui()
    local captured = {}
    local guiMock = package.loaded["GUI.Gui"]
    local origDraw = guiMock.draw
    guiMock.draw = function(_, num, denom, bpm)
        captured.num, captured.denom, captured.bpm = num, denom, bpm
        return false
    end

    reaper._timeSigNum, reaper._timeSigDenom, reaper._bpm = 5, 8, 132
    Live.loop()
    guiMock.draw = origDraw

    lu.assertEquals(captured.num, 5)
    lu.assertEquals(captured.denom, 8)
    lu.assertEquals(captured.bpm, 132)
end

os.exit(lu.LuaUnit.run())