package com.tenneytech.zelda3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** The settings with the app's own `settings.json` and the repo's `zelda3.ini`. */
class SettingsTest {
    @get:Rule val temporary = TemporaryFolder()
    private val schema = Schema(File("src/main/assets/settings.json").readText())
    private val template = File("../../zelda3.ini")
    private val folder get() = temporary.root
    private val userFile get() = File(folder, "zelda3.user.ini")

    @Before fun copyTemplate() {
        template.copyTo(File(folder, "zelda3.ini"))
    }

    private fun settings() = Settings(folder, schema)

    @Test fun everySettingIsInTheTemplateOrHasADefault() {
        val ini = IniDocument(template.readText())
        for (setting in schema.panes.flatMap { it.groups }.flatMap { it.settings }) {
            assertTrue(setting.id, ini.value(setting.section, setting.key) != null || setting.builtIn.isNotEmpty() || setting.kind == "toggle")
        }
    }

    @Test fun eachStyleMatchesAfterItsUse() {
        for (style in schema.styles) {
            settings().apply(style)
            assertEquals(style.title, settings().style?.title)
        }
    }

    @Test fun aChangeOutsideTheStyleKeepsIt() {
        settings().apply(schema.styles.first())
        settings().diorama = true
        assertEquals("Modern", settings().style?.title)
        settings().turn(schema.setting("Features.Jump"), false)
        assertNull(settings().style)
    }

    @Test fun theFirstSettingsAreModernWithTheLook() {
        settings().writeFirst()
        assertEquals("Modern", settings().style?.title)
        assertTrue(settings().diorama)
        assertEquals("150", settings()[schema.setting("Features.ZoomOut")])
        // A file that is there stays.
        userFile.writeText("[General]\nAutosave = 0\n")
        settings().writeFirst()
        assertEquals("[General]\nAutosave = 0\n", userFile.readText())
    }

    @Test fun theLookGoesOffAgain() {
        settings().diorama = true
        assertTrue(settings().diorama)
        settings().diorama = false
        assertFalse(settings().diorama)
        val ini = IniDocument(userFile.readText())
        assertEquals("SDL", ini.value("Graphics", "OutputMethod"))
        assertEquals("", ini.value("Graphics", "Shader"))
    }

    @Test fun theFrameRateIsItsOwnSetting() {
        settings().writeFirst()
        assertFalse(settings().smooth)
        settings().smooth = true
        assertTrue(settings().smooth)
        assertEquals("120", IniDocument(userFile.readText()).value("Graphics", "FrameRate"))
        settings().apply(schema.styles.last())
        settings().diorama = false
        assertTrue(settings().smooth)
        settings().smooth = false
        assertEquals("60", IniDocument(userFile.readText()).value("Graphics", "FrameRate"))
    }

    @Test fun aStyleKeepsAnotherZoom() {
        val zoom = schema.setting("Features.ZoomOut")
        settings()[zoom] = "200"
        settings().apply(schema.styles.first())
        assertEquals("200", settings()[zoom])
        settings().apply(schema.styles.last())
        assertEquals("100", settings()[zoom])
    }

    @Test fun aNeedOfANeedCounts() {
        settings().apply(schema.styles.first())
        val zoom = schema.setting("Features.ZoomOut")
        assertEquals(emptyList<String>(), settings().missingNeeds(zoom))
        settings().turn(schema.setting("Graphics.NewRenderer"), false)
        assertEquals(1, settings().missingNeeds(zoom).size)
    }

    @Test fun twoButtonsChangePlaces() {
        assertEquals(listOf("B", "A"), settings().buttons.subList(6, 8))
        settings().assign("A", 6)
        assertEquals(listOf("A", "B"), settings().buttons.subList(6, 8))
        settings().run { reset(controls) }
        assertEquals(listOf("B", "A"), settings().buttons.subList(6, 8))
    }

    @Test fun anEditChangesOnlyItsLine() {
        val before = template.readText()
        val ini = IniDocument(before)
        assertEquals(before, ini.text)
        ini.set("Features", "Jump", "1")
        val changed = before.lines().zip(ini.text.lines()).count { (a, b) -> a != b }
        assertEquals(1, changed)
        assertEquals(before.lines().size, ini.text.lines().size)
    }

    @Test fun iniRules() {
        val ini = IniDocument("[A]\r\nx = 1 # one\r\n# y = 2\r\n[b]\r\nX=3\r\n")
        assertEquals("1", ini.value("a", "X"))
        ini.set("A", "x", "5")
        ini.set("A", "y", "6")
        ini.set("A", "z", "7")
        ini.set("C", "w", "8")
        assertEquals("[A]\r\nx = 5 # one\r\ny = 6\r\nz = 7\r\n[b]\r\nX=3\r\n\r\n[C]\r\nw = 8\r\n", ini.text)
    }

    @Test fun aWrongFileIsNotTheRom() {
        assertFalse(GameFolder.isTheRom(ByteArray(1 shl 20)))
        val rom = File("../../zelda3.sfc")
        if (rom.exists()) {
            assertTrue(GameFolder.isTheRom(rom.readBytes()))
            assertTrue(GameFolder.isTheRom(ByteArray(0x200) + rom.readBytes()))
        }
    }
}
