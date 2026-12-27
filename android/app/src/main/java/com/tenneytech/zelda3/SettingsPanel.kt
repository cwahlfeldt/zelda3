package com.tenneytech.zelda3

import android.annotation.SuppressLint
import android.app.AlertDialog
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView

/**
 * The settings over the game, as in the iPad app (`ios/Zelda3/Settings.swift`): the style, the 3D
 * look, the controls and every setting. A finger, a keyboard and a controller can all use it.
 */
@SuppressLint("ViewConstructor", "UseSwitchCompatOrMaterialCode")
class SettingsPanel(private val activity: GameActivity, private val settings: Settings, private val close: () -> Unit) : FrameLayout(activity) {
    private val schema = settings.schema
    private val title = text(19f, Color.WHITE).apply { gravity = Gravity.CENTER }
    private val back = button("‹ Back") { back() }
    private val list = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
    private val scroll = ScrollView(activity).apply { addView(list) }
    /** What brings each row of this page up to date after a change. */
    private val updates = ArrayList<() -> Unit>()
    private var onFirstPage = true
    /** Where the first page was, for the way back to it. */
    private var firstPageY = 0
    private var firstPageRow = 0

    init {
        setBackgroundColor(Color.argb(140, 0, 0, 0))
        setOnClickListener { close() }
        val done = button("Done") { close() }
        val bar = FrameLayout(activity).apply {
            setPadding(dp(8), dp(8), dp(8), dp(4))
            addView(back, LayoutParams(WRAP_CONTENT, dp(44), Gravity.START or Gravity.CENTER_VERTICAL))
            addView(title, LayoutParams(WRAP_CONTENT, WRAP_CONTENT, Gravity.CENTER))
            addView(done, LayoutParams(WRAP_CONTENT, dp(44), Gravity.END or Gravity.CENTER_VERTICAL))
        }
        val card = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            isClickable = true  // A touch on the card must not close it.
            clipToOutline = true
            background = GradientDrawable().apply {
                cornerRadius = dp(26).toFloat()
                setColor(0xFF15201C.toInt())
            }
            addView(bar, MATCH_PARENT, WRAP_CONTENT)
            addView(scroll, LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))
        }
        addView(card)
        firstPage()
    }

    /** At most 640 x 780 dp, in the middle, and clear of the edges. */
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val margin = dp(12)
        getChildAt(0).layoutParams = LayoutParams(
            minOf(dp(640), MeasureSpec.getSize(widthMeasureSpec) - margin * 2),
            minOf(dp(780), MeasureSpec.getSize(heightMeasureSpec) - margin * 2), Gravity.CENTER)
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }

    /** For a controller or a keyboard: the first row, or the row that it was on. */
    fun takeFocus() {
        if (findFocus() == null) list.getFocusables(View.FOCUS_DOWN).firstOrNull()?.requestFocus()
    }

    /** One page back, or the end of the settings. */
    fun back() {
        if (onFirstPage) return close()
        firstPage()
        scroll.post {
            scroll.scrollTo(0, firstPageY)
            list.getChildAt(firstPageRow)?.requestFocus()
        }
    }

    // The pages

    private fun page(name: String, isFirst: Boolean = false, fill: () -> Unit) {
        if (onFirstPage && !isFirst) {
            firstPageY = scroll.scrollY
            firstPageRow = list.indexOfChild(list.focusedChild).coerceAtLeast(0)
        }
        onFirstPage = isFirst
        title.text = name
        back.visibility = if (isFirst) View.GONE else View.VISIBLE
        updates.clear()
        list.removeAllViews()
        fill()
        list.addView(View(activity), MATCH_PARENT, dp(16))
        update()
        scroll.scrollTo(0, 0)
        if (!isFirst) list.getFocusables(View.FOCUS_DOWN).firstOrNull()?.requestFocus()
    }

    private fun firstPage() = page("Settings", isFirst = true) {
        header("Style")
        for (style in schema.styles) {
            val mark = RadioButton(activity)
            row(style.title, style.summary, mark) { settings.apply(style) }
            updates += { mark.isChecked = settings.style == style }
        }
        note { if (settings.style == null) "Custom: the settings match no style." else null }
        header("Picture")
        toggle("3D Look", "The world leans back like a small model on a table, with shadows and soft edges. Hearts, text and menus stay flat and sharp.",
            { settings.diorama }) { settings.diorama = it }
        toggle("120 Frames a Second", "Everything moves in twice as many steps on a 120 Hz screen. The game keeps its normal speed. It uses more battery.",
            { settings.smooth }) { settings.smooth = it }
        header("Controls")
        choice("On-screen controls", "Automatic shows them while no controller is connected.",
            TouchControls.entries.map { Option(it.name, it.title) }, { TouchControls.read(activity.preferences).name }) {
            TouchControls.write(TouchControls.valueOf(it), activity.preferences)
            activity.showControls()
        }
        row("Controller buttons", null, text(22f, GREY).apply { text = "›" }) { buttonsPage() }
        header("Every setting")
        for (pane in schema.panes) {
            row(pane.title, null, text(22f, GREY).apply { text = "›" }) { settingsPage(pane) }
        }
    }

    private fun settingsPage(pane: Pane) = page(pane.title) {
        for (group in pane.groups) {
            header(group.name)
            for (setting in group.settings) settingRow(setting)
        }
    }

    private fun settingRow(setting: Setting) {
        val view = when (setting.kind) {
            "choice" -> choice(setting.label, setting.help, setting.choices, { settings[setting] }) { settings[setting] = it }
            // The picture takes the shape of the screen, so the choice is wide or not.
            "aspectRatio" -> toggle("Wide picture", "The picture fills the screen and shows more of the world. Off: 4:3, as on the SNES.",
                { settings.isOn(setting) }) { settings.turn(setting, it) }
            else -> toggle(setting.label, setting.help, { settings.isOn(setting) }) { settings.turn(setting, it) }
        }
        if (setting.needs.isEmpty()) return
        updates += {
            val works = settings.missingNeeds(setting).isEmpty()
            view.isEnabled = works
            view.isFocusable = works
            view.alpha = if (works) 1f else 0.45f
        }
        note { settings.missingNeeds(setting).joinToString("\n").ifEmpty { null } }
    }

    private fun buttonsPage() = page("Controller Buttons") {
        header("The game's button, and the controller button for it")
        val uses = listOf("", "", "", "", "Save menu", "Item menu", "Lift, talk, dash", "Sword", "Map", "Use the item", "", "")
        schema.gameButtons.forEachIndexed { index, name ->
            choice(name, uses[index].ifEmpty { null }, schema.controllerButtons, { settings.buttons[index] }) { settings.assign(it, index) }
        }
        note { "The names are those of an Xbox controller. A button that another row has changes places with it. The left stick always moves Link." }
        row("Reset to defaults", null, null) { settings.reset(settings.controls) }
    }

    // The rows

    private fun update() = updates.forEach { it() }

    private fun header(name: String) = list.addView(text(13f, activity.getColor(R.color.gold)).apply {
        text = name
        setPadding(dp(20), dp(18), dp(20), dp(6))
    })

    /** Text under a row that comes and goes. */
    private fun note(words: () -> String?) {
        val view = text(13f, GREY).apply { setPadding(dp(20), dp(2), dp(20), dp(10)) }
        list.addView(view)
        updates += {
            view.text = words()
            view.visibility = if (view.text.isEmpty()) View.GONE else View.VISIBLE
        }
    }

    private fun row(name: String, help: String?, end: View?, action: () -> Unit): View {
        val words = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            addView(text(16f, Color.WHITE).apply { text = name })
            if (help != null) addView(text(13f, GREY).apply { text = help })
        }
        val row = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(52)
            setPadding(dp(20), dp(9), dp(16), dp(9))
            isFocusable = true
            setBackgroundResource(TypedValue().also { activity.theme.resolveAttribute(android.R.attr.selectableItemBackground, it, true) }.resourceId)
            addView(words, LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f))
            if (end != null) {
                // The row takes the touch, not the switch in it.
                end.isClickable = false
                end.isFocusable = false
                addView(end, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { marginStart = dp(14) })
            }
            setOnClickListener {
                action()
                update()
            }
        }
        list.addView(row, MATCH_PARENT, WRAP_CONTENT)
        return row
    }

    private fun toggle(name: String, help: String?, isOn: () -> Boolean, turn: (Boolean) -> Unit): View {
        val switch = Switch(activity)
        updates += { switch.isChecked = isOn() }
        return row(name, help, switch) { turn(!isOn()) }
    }

    private fun choice(name: String, help: String?, options: List<Option>, now: () -> String, choose: (String) -> Unit): View {
        val label = text(15f, activity.getColor(R.color.gold)).apply { maxWidth = dp(200) }
        updates += { label.text = options.firstOrNull { it.value == now() }?.label ?: now().ifEmpty { "None" } }
        return row(name, help, label) {
            AlertDialog.Builder(activity).setTitle(name)
                .setSingleChoiceItems(options.map { it.label }.toTypedArray(), options.indexOfFirst { it.value == now() }) { dialog, index ->
                    choose(options[index].value)
                    update()
                    dialog.dismiss()
                }
                .show()
        }
    }

    private fun button(name: String, action: () -> Unit) = text(16f, activity.getColor(R.color.gold)).apply {
        text = name
        gravity = Gravity.CENTER
        setPadding(dp(14), 0, dp(14), 0)
        isFocusable = true
        setBackgroundResource(TypedValue().also { activity.theme.resolveAttribute(android.R.attr.selectableItemBackgroundBorderless, it, true) }.resourceId)
        setOnClickListener { action() }
    }

    private fun text(size: Float, color: Int) = TextView(activity).apply {
        textSize = size
        setTextColor(color)
    }

    private fun dp(size: Int) = activity.dp(size)

    private companion object {
        const val GREY = 0xFFA9B5AF.toInt()
    }
}
