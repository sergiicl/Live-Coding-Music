--  Tests unitarios para Music
package.path = "./?.lua;./Tracks/?.lua;./Libs/?.lua;" .. package.path

local lu = require("Libs.luaunit")
local Music = require("Tracks.Music")

TestsMusic  = {}

-- 1. Notas naturales y octava por defecto (4)
function TestsMusic:testNotasNaturalesYOctavaPorDefecto()
    local res = Music.parse_notes({ "c4", "a4", "c", "g" }, nil, nil, nil)
    lu.assertEquals(res, { 60, 69, 60, 67 })
end

-- 2. Alteraciones con sostenidos y bemoles
function TestsMusic:testAlteracionesSostenidosYBemoles()
    local res = Music.parse_notes({ "f#3", "bb2", "c#5", "eb4" }, nil, nil, nil)
    lu.assertEquals(res, { 54, 46, 73, 63 })
end

-- 3. Octavas extremas y recorte al límite máximo MIDI (127)
function TestsMusic:testOctavasExtremasYLimiteMidi()
    -- c-1 = 0, g9 = 127, a9 = 129 (fuera de rango -> -1)
    local res = Music.parse_notes({ "c-1", "g9", "a9", "b9" }, nil, nil, nil)
    lu.assertEquals(res, { 0, 127, -1, -1 })
end

-- 4. Silencios intercalados con notas
function TestsMusic:testSilenciosYNotas()
    local res = Music.parse_notes({ "c4", "-", "e4", "-" }, nil, nil, nil)
    lu.assertEquals(res, { 60, -1, 64, -1 })
end

-- 5. Acordes manuales [...]
function TestsMusic:testAcordesManuales()
    local res = Music.parse_notes({
        { "c4", "e4", "g4" },
        { "f#3", "a3", "c#4" }
    }, nil, nil, nil)

    lu.assertEquals(res, {
        { 60, 64, 67 },
        { 54, 57, 61 }
    })
end

-- 6. Tríadas romanas básicas en Do Mayor por defecto
function TestsMusic:testTriadasRomanasEnDoMayorPorDefecto()
    local res = Music.parse_notes({ "I", "ii", "V", "vi" }, nil, nil, nil)
    lu.assertEquals(res, {
        { 60, 64, 67 }, -- C Mayor
        { 62, 65, 69 }, -- D menor
        { 67, 71, 74 }, -- G Mayor
        { 69, 72, 76 }  -- A menor
    })
end

-- 7. Transporte mediante .key()
function TestsMusic:testCambioDeTonalidadConKey()
    local res = Music.parse_notes({ "I", "IV", "V" }, "g3", "major", nil)
    lu.assertEquals(res, {
        { 55, 59, 62 }, -- G3 Mayor
        { 60, 64, 67 }, -- C4 Mayor
        { 62, 66, 69 }  -- D4 Mayor
    })
end

-- 8. Modo menor natural (.mode("minor"))
function TestsMusic:testModoMenorNatural()
    local res = Music.parse_notes({ "i", "III", "VI", "VII" }, "c4", "minor", nil)
    lu.assertEquals(res, {
        { 60, 63, 67 }, -- Cm
        { 63, 67, 70 }, -- Eb Mayor
        { 68, 72, 75 }, -- Ab Mayor
        { 70, 74, 77 }  -- Bb Mayor
    })
end

-- 9. Alias de cualidades y séptimas
function TestsMusic:testAliasDeCualidadesYSeptimas()
    local res = Music.parse_notes({ "Imaj7", "iim7", "iim7b5", "viidim7", "IIIaug" }, "c4", "major", nil)
    lu.assertEquals(res, {
        { 60, 64, 67, 71 }, -- Cmaj7
        { 62, 65, 69, 72 }, -- Dm7
        { 62, 65, 68, 72 }, -- Dm7b5
        { 71, 74, 77, 80 }, -- Bdim7
        { 64, 68, 72 }      -- Eaug
    })
end

-- 10. Extensiones complejas (minmaj7, maj7#5, 6-9)
function TestsMusic:testExtensionesComplejas()
    local res = Music.parse_notes({ "iminmaj7", "Imaj7#5", "I6-9" }, "c4", "major", nil)
    lu.assertEquals(res, {
        { 60, 63, 67, 71 },     -- Cm(maj7)
        { 60, 64, 68, 71 },     -- Cmaj7#5
        { 60, 64, 67, 69, 74 }  -- C6/9
    })
end

-- 11. Inversiones de acordes romanos (b = 1ª inversión, c = 2ª inversión)
function TestsMusic:testInversionesDeAcordesRomanos()
    local res = Music.parse_notes({ "I", "Ib", "Ic" }, "c4", "major", nil)
    lu.assertEquals(res, {
        { 60, 64, 67 }, -- Fundamental (C-E-G)
        { 64, 67, 72 }, -- 1ª inversión (E-G-C5)
        { 67, 72, 76 }  -- 2ª inversión (G-C5-E5)
    })
end

-- 12. Escalas modales y nombres con guion bajo
function TestsMusic:testEscalasModalesYConGuionBajo()
    -- En Re Dórico (d4=62), el IV grado es Sol (67) Mayor
    local dorian = Music.parse_notes({ "IV" }, "d4", nil, "Dorian")
    lu.assertEquals(dorian, { { 67, 71, 74 } })

    -- Escala escrita con guion bajo ("Harmonic_Minor" -> "Harmonic Minor")
    local harmMinor = Music.parse_notes({ "V" }, "c4", nil, "Harmonic_Minor")
    lu.assertEquals(harmMinor, { { 67, 71, 74 } })
end

-- 13. Alias de escalas (case-insensitive) y prioridad de .scale() sobre .mode()
function TestsMusic:testAliasDeEscalasYPrioridadSobreMode()
    -- "Aeolian" es alt_name de "Natural Minor" en musicutil
    local aeolian = Music.parse_notes({ "i" }, "a3", nil, "aeolian")
    lu.assertEquals(aeolian, { { 57, 60, 64 } })

    -- Aunque mode sea "minor", debe prevalecer scale ("Dorian")
    local override = Music.parse_notes({ "IV" }, "d4", "minor", "Dorian")
    lu.assertEquals(override, { { 67, 71, 74 } })
end

-- 14. Error semántico cuando la escala no existe
function TestsMusic:testErrorEscalaInexistente()
    lu.assertErrorMsgContains("Escala no reconocida", Music.parse_notes, { "I" }, "c4", nil, "EscalaInventada")
end

os.exit(lu.LuaUnit.run())