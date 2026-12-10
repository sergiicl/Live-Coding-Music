-- Tests unitarios para CommandParses
package.path = "./?.lua;./Parsing/?.lua;./Libs/?.lua;" .. package.path

local lu = require("Libs.luaunit")
local CommandParser = require("Parsing.CommandParser")

TestsParser = {}

-- 1. Melodía básica con notas, octava por defecto y silencios
function TestsParser:testMelodiaBasicaNotasYSilencios()
    local ast = CommandParser.parse_cmd("p1 = N(c4, d, -, g5)")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.name, "p1")
    lu.assertEquals(ast.notes, { "c4", "d", "-", "g5" })
    lu.assertEquals(ast.attributes, {})
end

-- 2. Acordes manuales dentro de N()
function TestsParser:testAcordesManualesEnN()
    local ast = CommandParser.parse_cmd("p1 = N([c4, e4, g4], -, [f#3, a3, c#4])")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.notes, {
        { "c4", "e4", "g4" },
        "-",
        { "f#3", "a3", "c#4" }
    })
end

-- 3. Validación léxica de notas (alteraciones permitidas vs prohibidas)
function TestsParser:testAlteracionesYOctavasDeNotas()
    -- Válidas: a/d/g con # o b; b/e solo con b; c/f solo con #; octava -1 a 9
    local ast = CommandParser.parse_cmd("p1 = N(ab2, d#4, gb3, bb1, eb4, c#5, f#-1)")
    lu.assertNotNil(ast)

    -- Inválidas 
    lu.assertNil(CommandParser.parse_cmd("p1 = N(e#4)")) -- e no admite #
    lu.assertNil(CommandParser.parse_cmd("p1 = N(b#4)")) -- b no admite #
    lu.assertNil(CommandParser.parse_cmd("p1 = N(cb4)")) -- c no admite b
    lu.assertNil(CommandParser.parse_cmd("p1 = N(fb4)")) -- f no admite b
    lu.assertNil(CommandParser.parse_cmd("p1 = N(C4)"))  -- mayúscula no permitida
    lu.assertNil(CommandParser.parse_cmd("p1 = N(c10)")) -- octava de dos dígitos
end

-- 4. Progresión en P()
function TestsParser:testProgresionBasicaGradosRomanos()
    local ast = CommandParser.parse_cmd("prog = P(I, V, vi, IV, -)")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.name, "prog")
    lu.assertEquals(ast.notes, { "I", "V", "vi", "IV", "-" })
end

-- 5. Grados romanos + extensiones
function TestsParser:testGradosRomanosCualidadesYExtensiones()
    local ast = CommandParser.parse_cmd("prog = P(Imaj7, iim7b5, V7, viio, IIIaug, iv6-9, V13)")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.notes, { "Imaj7", "iim7b5", "V7", "viio", "IIIaug", "iv6-9", "V13" })
end

-- 6. Grados romanos con inversiones (b - g)
function TestsParser:testGradosRomanosConInversiones()
    local ast = CommandParser.parse_cmd("prog = P(Ib, V7c, ivd, viioe)")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.notes, { "Ib", "V7c", "ivd", "viioe" })
end

-- 7. Atributo .dur() con enteros y decimales
function TestsParser:testAtributoDuracion()
    local ast = CommandParser.parse_cmd("p1 = N(c4, d4, e4).dur(1, 0.5, 0.25)")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.attributes.dur, { 1, 0.5, 0.25 })

    lu.assertNil(CommandParser.parse_cmd("p1 = N(c4).dur()"))
    lu.assertNil(CommandParser.parse_cmd("p1 = N(c4).dur(-1)"))
end

-- 8. Atributos .key() y .mode()
function TestsParser:testAtributosKeyYMode()
    local ast = CommandParser.parse_cmd("p1 = P(i, iv, V).key(f#3).mode(minor)")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.attributes.key, "f#3")
    lu.assertEquals(ast.attributes.mode, "minor")

    -- .mode() solo major y minor
    lu.assertNil(CommandParser.parse_cmd("p1 = P(I).mode(dorian)"))
    lu.assertNil(CommandParser.parse_cmd("p1 = P(I).key(invalid)"))
end

-- 9. Atributo .scale() con espacios y guiones bajos
function TestsParser:testAtributoEscala()
    local ast1 = CommandParser.parse_cmd("p1 = P(i, iv).scale(Harmonic Minor)")
    lu.assertNotNil(ast1)
    lu.assertEquals(ast1.attributes.scale, "Harmonic Minor")

    local ast2 = CommandParser.parse_cmd("p1 = P(i, iv).scale(Harmonic_Minor)")
    lu.assertNotNil(ast2)
    lu.assertEquals(ast2.attributes.scale, "Harmonic_Minor")
end

-- 10. Atributo .synth()
function TestsParser:testAtributoSynth()
    local ast = CommandParser.parse_cmd("p1 = N(c2).synth(bass_1)")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.attributes.synth, "bass_1")

    -- Que no admita comillas
    lu.assertNil(CommandParser.parse_cmd('p1 = N(c2).synth("bass")'))
end

-- 11. Encadenamiento de todo en distinto orden
function TestsParser:testEncadenamientoMultipleAtributos()
    local cmd = "lead = P(I, vi, ii, V).synth(lead).scale(Dorian).key(d4).mode(major).dur(1, 0.5)"
    local ast = CommandParser.parse_cmd(cmd)
    lu.assertNotNil(ast)
    lu.assertEquals(ast.attributes, {
        synth = "lead",
        scale = "Dorian",
        key   = "d4",
        mode  = "major",
        dur   = { 1, 0.5 }
    })
end

-- 12. Validación de nombres de patrones
function TestsParser:testNombresDePatrones()
    lu.assertNotNil(CommandParser.parse_cmd("bajo_principal_2 = N(c2)"))
    lu.assertNil(CommandParser.parse_cmd("2bajo = N(c2)"))     -- no puede empezar por número
    lu.assertNil(CommandParser.parse_cmd("_bajo = N(c2)"))     -- no puede empezar por guion bajo
    lu.assertNil(CommandParser.parse_cmd("bajo-uno = N(c2)"))  -- no admite guion medio
end

-- 13. Espacios, tabulaciones y comentarios
function TestsParser:testEspaciosYComentarios()
    local ast = CommandParser.parse_cmd("  \t p1  =  N( c4 ,  e4 ) .dur( 0.5 )  -- hola")
    lu.assertNotNil(ast)
    lu.assertEquals(ast.name, "p1")
    lu.assertEquals(ast.notes, { "c4", "e4" })
    lu.assertEquals(ast.attributes.dur, { 0.5 })
end

-- 14. Errores de sintaxis y mezclas prohibida 
function TestsParser:testErroresDeSintaxisYConstructores()
    lu.assertNil(CommandParser.parse_cmd("p1 = N(I, IV, V)"))     -- romanos prohibidos en N()
    lu.assertNil(CommandParser.parse_cmd("p1 = P(c4, e4, g4)"))   -- notas prohibidas en P()
    lu.assertNil(CommandParser.parse_cmd("p1 = P([I, IV])"))      -- corchetes prohibidos en P()
    lu.assertNil(CommandParser.parse_cmd("p1 = N()"))             -- argumento vacío
    lu.assertNil(CommandParser.parse_cmd("p1 = P()"))             -- argumento vacío
    lu.assertNil(CommandParser.parse_cmd("p1 = N(c4"))            -- paréntesis sin cerrar
    lu.assertNil(CommandParser.parse_cmd(""))                     -- línea vacía
    lu.assertNil(CommandParser.parse_cmd("-- solo comentario"))   -- solo comentario
end

os.exit(lu.LuaUnit.run())