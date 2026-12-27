package com.tenneytech.zelda3

import org.json.JSONArray
import org.json.JSONObject
import java.io.File

class Option(val value: String, val label: String)

/** A thing that a setting needs before it does something. */
class Need(val setting: String, val text: String)

class Setting(json: JSONObject) {
    val section: String = json.getString("section")
    val key: String = json.getString("key")
    val id = "$section.$key"
    val label: String = json.getString("label")
    val help: String? = json.optString("help").ifEmpty { null }
    val kind: String = json.getString("kind")
    val builtIn: String = json.getString("builtIn")
    val choices = json.optJSONArray("choices").orEmpty().map(::option)
    val needs = json.optJSONArray("needs").orEmpty().map { Need(it.getString("setting"), it.getString("text")) }
    private val numericOnly = json.optBoolean("numericOnly")

    /** On: a wide picture, a toggle that is on, or a choice other than the game's own default. */
    fun isOn(value: String) = when (kind) {
        "aspectRatio" -> ratioIn(value) != "4:3"
        "toggle" -> if (numericOnly) (value.takeWhile { it.isDigit() || it == '-' }.toIntOrNull() ?: 0) != 0
                    else value.lowercase() in setOf("1", "true", "yes", "on")
        else -> value.isNotEmpty() && value != builtIn
    }
}

class Group(val name: String, val settings: List<Setting>)
class Pane(val title: String, val groups: List<Group>)

/** A style: it turns the settings in [on] on, and the other managed settings off. */
class Style(json: JSONObject) {
    val title: String = json.getString("title")
    val summary: String = json.getString("summary")
    /** Each setting with the value for one that was off. */
    val on: Map<String, String> = json.getJSONObject("on").let { values -> values.keys().asSequence().associateWith { values.getString(it) } }
}

/** `settings.json`, which the launcher's test makes from its own list (`AndroidSettingsTests.swift`). */
class Schema(json: String) {
    private val file = JSONObject(json)
    private val byId = file.getJSONArray("settings").orEmpty().map(::Setting).associateBy { it.id }
    val panes = file.getJSONArray("panes").orEmpty().map { pane ->
        Pane(pane.getString("title"), pane.getJSONArray("groups").orEmpty().map { group ->
            Group(group.getString("name"), group.getJSONArray("settings").strings().map(::setting))
        })
    }
    /** Modern, Classic widescreen and Classic. */
    val styles = file.getJSONArray("presets").orEmpty().map(::Style)
    val managed = file.getJSONArray("managed").strings().map(::setting)
    val gameButtons = file.getJSONArray("snesButtons").strings()
    val controllerButtons = file.getJSONArray("gamepadButtons").orEmpty().map(::option)

    fun setting(id: String) = byId.getValue(id)
}

private fun option(json: JSONObject) = Option(json.getString("value"), json.getString("label"))
private fun JSONArray?.orEmpty() = if (this == null) emptyList() else List(length()) { getJSONObject(it) }
private fun JSONArray.strings() = List(length()) { getString(it) }

private val ratios = setOf("4:3", "16:9", "16:10", "18:9")
private fun parts(value: String) = value.split(",").map { it.trim() }
private fun ratioIn(value: String) = parts(value).lastOrNull { it in ratios } ?: "4:3"

/**
 * The player's settings, `zelda3.user.ini` in the game's folder. The game reads that file in
 * place of `zelda3.ini`, so the first one is a copy of it. Each change saves at once. The rules
 * are those of `SettingsStore.swift` and `Presets.swift` in the launcher.
 */
class Settings(private val folder: File, val schema: Schema) {
    private val template = IniDocument(read("zelda3.ini") ?: "")
    private val file get() = File(folder, "zelda3.user.ini")
    private val document = IniDocument(read("zelda3.user.ini") ?: template.text)

    /** The file's text, to see whether something changed. */
    val text get() = document.text

    private fun read(name: String) = File(folder, name).takeIf { it.exists() }?.readText()

    operator fun get(setting: Setting): String = document.value(setting.section, setting.key) ?: default(setting)
    private fun default(setting: Setting) = template.value(setting.section, setting.key) ?: setting.builtIn

    fun isOn(setting: Setting) = setting.isOn(get(setting))

    operator fun set(setting: Setting, value: String) = write(listOf(setting to value))

    fun turn(setting: Setting, on: Boolean) =
        set(setting, if (setting.kind == "aspectRatio") withRatio(get(setting), on) else if (on) "1" else "0")

    fun reset(setting: Setting) = set(setting, default(setting))

    /** The needs of a setting that are not met, also the needs of what it needs. */
    fun missingNeeds(setting: Setting): List<String> = setting.needs.flatMap { need ->
        val needed = schema.setting(need.setting)
        if (isOn(needed)) missingNeeds(needed) else listOf(need.text)
    }.distinct()

    /** The style that matches the settings, or null when they match none. */
    val style get() = schema.styles.firstOrNull { style -> schema.managed.all { isOn(it) == (it.id in style.on) } }

    fun apply(style: Style) = write(schema.managed.map { it to valueFor(style, it) })

    private fun valueFor(style: Style, setting: Setting): String {
        val now = get(setting)
        val on = style.on[setting.id]
        return when {
            setting.kind == "aspectRatio" -> withRatio(now, on != null)
            on == null -> if (setting.kind == "toggle") "0" else setting.builtIn
            setting.kind == "toggle" -> "1"
            // A choice that is on keeps its value, such as another zoom.
            else -> if (setting.isOn(now)) now else on
        }
    }

    private fun withRatio(value: String, wide: Boolean): String {
        if ((ratioIn(value) != "4:3") == wide) return value
        val extend = if ("extend_y" in parts(value)) "extend_y, " else ""
        return extend + if (wide) "16:9" else "4:3"
    }

    /** The 3D look: two settings, as in `Diorama.swift`. */
    var diorama: Boolean
        get() = get(output).startsWith("OpenGL") && get(shader) == DIORAMA
        set(on) = write(if (on) listOf(output to "OpenGL", shader to DIORAMA) else listOf(output to default(output), shader to ""))

    /** 120 pictures a second, as in `Diorama.swift`. */
    var smooth: Boolean
        get() = get(frameRate) == "120"
        set(on) = set(frameRate, if (on) "120" else "60")

    private val frameRate get() = schema.setting("Graphics.FrameRate")
    private val output = Setting(JSONObject("""{"section":"Graphics","key":"OutputMethod","label":"","kind":"choice","builtIn":"SDL"}"""))
    private val shader = Setting(JSONObject("""{"section":"Graphics","key":"Shader","label":"","kind":"choice","builtIn":""}"""))

    /** The controller button for each button of the game, in the order of [Schema.gameButtons]. */
    var buttons: List<String>
        get() = parts(get(controls)).map(::buttonName).let { it + List(maxOf(schema.gameButtons.size - it.size, 0)) { "" } }
        set(names) = set(controls, names.joinToString(", "))

    val controls get() = schema.setting("GamepadMap.Controls")

    /** The game also reads L1 and R1, and any case. */
    private fun buttonName(name: String) = when (name.lowercase()) {
        "l1" -> "Lb"
        "r1" -> "Rb"
        else -> schema.controllerButtons.firstOrNull { it.value.equals(name, ignoreCase = true) }?.value ?: name
    }

    /** Gives a controller button to a button of the game. The one that had it gets the old one. */
    fun assign(button: String, index: Int) {
        val names = buttons.toMutableList()
        names.indexOf(button).takeIf { it >= 0 }?.let { names[it] = names[index] }
        names[index] = button
        buttons = names
    }

    /** What the first setup writes: the first style, Modern, and the 3D look. */
    fun writeFirst() {
        if (file.exists()) return
        apply(schema.styles.first())
        diorama = true
    }

    private fun write(values: List<Pair<Setting, String>>) {
        for ((setting, value) in values) document.set(setting.section, setting.key, value)
        // In one step, so that an end of the app in the middle leaves the old file.
        val next = File(folder, "zelda3.user.ini.new")
        next.writeText(document.text)
        next.renameTo(file)
    }

    private companion object {
        const val DIORAMA = "shaders/diorama.glslp"
    }
}
