-- Tests unitarios para TrackManager
package.path = "./?.lua;./Tracks/?.lua;./Libs/?.lua;" .. package.path

local lu = require("Libs.luaunit")
-- Ajusta el nombre si en tu carpeta se llama TrackManager.lua o TrackManager_2.lua
local TrackManager = require("Tracks.TrackManager")

TestsTrackManager = {}

-- 1. Estructura básica de salida sin atributos opcionales
function TestsTrackManager:testEstructuraSalidaBasica()
    local ast = { name = "melodia", notes = { "c4" }, attributes = {} }
    local pattern = TrackManager.parse_ast(ast)

    lu.assertEquals(pattern.name, "melodia")
    lu.assertEquals(pattern.totalBeats, 1)
    lu.assertNil(pattern.synth)
    lu.assertEquals(#pattern.events, 1)
end

-- 2. Duración por defecto (1 negra por evento si se omite .dur)
function TestsTrackManager:testDuracionPorDefecto()
    local ast = { name = "p1", notes = { "c4", "d4", "e4", "f4" }, attributes = {} }
    local pattern = TrackManager.parse_ast(ast)

    lu.assertEquals(pattern.totalBeats, 4)
    for i = 1, 4 do
        lu.assertEquals(pattern.events[i].duration, 1)
        lu.assertEquals(pattern.events[i].startBeat, i - 1)
    end
end

-- 3. Asignación 1 a 1 de duraciones explícitas
function TestsTrackManager:testDuracionesExplicitasUnoAUno()
    local ast = {
        name = "p1",
        notes = { "c4", "d4", "e4", "f4" },
        attributes = { dur = { 0.25, 0.5, 0.75, 1.5 } }
    }
    local pattern = TrackManager.parse_ast(ast)

    lu.assertEquals(pattern.totalBeats, 3.0)
    lu.assertEquals(pattern.events[1].duration, 0.25)
    lu.assertEquals(pattern.events[2].duration, 0.5)
    lu.assertEquals(pattern.events[3].duration, 0.75)
    lu.assertEquals(pattern.events[4].duration, 1.5)
end

-- 4. Reparto cíclico cuando hay menos duraciones que notas
function TestsTrackManager:testRepartoCiclicoDeDuraciones()
    local ast = {
        name = "p1",
        notes = { "c4", "d4", "e4", "f4", "g4" },
        attributes = { dur = { 0.5, 1 } }
    }
    local pattern = TrackManager.parse_ast(ast)

    -- Secuencia esperada: 0.5, 1, 0.5, 1, 0.5 -> total = 3.5
    lu.assertEquals(pattern.totalBeats, 3.5)
    lu.assertEquals(pattern.events[1].duration, 0.5)
    lu.assertEquals(pattern.events[2].duration, 1)
    lu.assertEquals(pattern.events[3].duration, 0.5)
    lu.assertEquals(pattern.events[4].duration, 1)
    lu.assertEquals(pattern.events[5].duration, 0.5)
end

-- 5. Duraciones sobrantes (más duraciones que eventos)
function TestsTrackManager:testDuracionesSobrantes()
    local ast = {
        name = "p1",
        notes = { "c4", "e4" },
        attributes = { dur = { 0.5, 1, 2, 4 } }
    }
    local pattern = TrackManager.parse_ast(ast)

    lu.assertEquals(#pattern.events, 2)
    lu.assertEquals(pattern.totalBeats, 1.5)
end

-- 6. Cálculo acumulado de startBeat sin huecos ni solapamientos
function TestsTrackManager:testCalculoAcumuladoStartBeat()
    local ast = {
        name = "p1",
        notes = { "c4", "d4", "e4", "g4" },
        attributes = { dur = { 0.5, 0.75, 1, 0.25 } }
    }
    local pattern = TrackManager.parse_ast(ast)

    lu.assertEquals(pattern.events[1].startBeat, 0)
    lu.assertEquals(pattern.events[2].startBeat, 0.5)
    lu.assertEquals(pattern.events[3].startBeat, 1.25)
    lu.assertEquals(pattern.events[4].startBeat, 2.25)
    lu.assertEquals(pattern.totalBeats, 2.5)
end

-- 7. Clasificación correcta de nota, acorde y silencio
function TestsTrackManager:testClasificacionNotaAcordeYSilencio()
    local ast = {
        name = "p1",
        notes = { "c4", { "e4", "g4" }, "-" },
        attributes = { dur = { 1 } }
    }
    local pattern = TrackManager.parse_ast(ast)

    lu.assertEquals(pattern.events[1], { startBeat = 0, duration = 1, type = "note", notes = { 60 } })
    lu.assertEquals(pattern.events[2], { startBeat = 1, duration = 1, type = "chord", notes = { 64, 67 } })
    lu.assertEquals(pattern.events[3].type, "rest")
    lu.assertNil(pattern.events[3].notes)
end

-- 8. Progresión armónica delegando key y mode a Music
function TestsTrackManager:testProgresionConKeyYMode()
    local ast = {
        name = "prog",
        notes = { "i", "V" },
        attributes = { key = "c4", mode = "minor", dur = { 2 } }
    }
    local pattern = TrackManager.parse_ast(ast)

    lu.assertEquals(pattern.totalBeats, 4)
    lu.assertEquals(pattern.events[1], { startBeat = 0, duration = 2, type = "chord", notes = { 60, 63, 67 } })
    lu.assertEquals(pattern.events[2], { startBeat = 2, duration = 2, type = "chord", notes = { 67, 71, 74 } })
end

-- 9. Normalización a minúsculas del nombre del sintetizador
function TestsTrackManager:testNormalizacionMinusculasSynth()
    local ast = { name = "p1", notes = { "c4" }, attributes = { synth = "BASS" } }
    local pattern = TrackManager.parse_ast(ast)

    lu.assertEquals(pattern.synth, "bass")
end

-- 10. Todos los presets válidos de Synths son aceptados
function TestsTrackManager:testTodosLosPresetsValidosDeSynth()
    local presets = { "bass", "lead", "pad", "pluck", "bell" }
    for _, preset in ipairs(presets) do
        local ast = { name = "p1", notes = { "c4" }, attributes = { synth = preset } }
        local pattern = TrackManager.parse_ast(ast)
        lu.assertEquals(pattern.synth, preset)
    end
end

-- 11. Error semántico con duración cero o negativa
function TestsTrackManager:testErrorDuracionCeroONegativa()
    local astCero = { name = "p1", notes = { "c4" }, attributes = { dur = { 0 } } }
    local astNeg  = { name = "p1", notes = { "c4" }, attributes = { dur = { -0.5 } } }

    lu.assertErrorMsgContains("Duracion no valida", TrackManager.parse_ast, astCero)
    lu.assertErrorMsgContains("Duracion no valida", TrackManager.parse_ast, astNeg)
end

-- 12. Error semántico con duración que no es múltiplo de 0.25
function TestsTrackManager:testErrorDuracionNoMultiploDeCuarto()
    local ast1 = { name = "p1", notes = { "c4" }, attributes = { dur = { 0.3 } } }
    local ast2 = { name = "p1", notes = { "c4" }, attributes = { dur = { 1.15 } } }

    lu.assertErrorMsgContains("multiplo positivo de 0.25", TrackManager.parse_ast, ast1)
    lu.assertErrorMsgContains("multiplo positivo de 0.25", TrackManager.parse_ast, ast2)
end

-- 13. Error semántico si una duración sobrante es inválida
function TestsTrackManager:testErrorEnDuracionSobranteInvalida()
    local ast = { name = "p1", notes = { "c4" }, attributes = { dur = { 1, 0.1 } } }
    lu.assertErrorMsgContains("multiplo positivo de 0.25", TrackManager.parse_ast, ast)
end

-- 14. Error semántico con instrumento inexistente
function TestsTrackManager:testErrorSynthInexistente()
    local ast = { name = "p1", notes = { "c4" }, attributes = { synth = "piano" } }
    lu.assertErrorMsgContains("Instrumento no reconocido", TrackManager.parse_ast, ast)
end

os.exit(lu.LuaUnit.run())