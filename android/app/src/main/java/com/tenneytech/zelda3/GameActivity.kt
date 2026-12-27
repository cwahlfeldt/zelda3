package com.tenneytech.zelda3

import android.content.SharedPreferences
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.hardware.input.InputManager
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.view.Gravity
import android.view.InputDevice
import android.view.KeyEvent
import android.view.Surface
import android.view.SurfaceHolder
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.widget.FrameLayout
import android.widget.ImageButton
import org.libsdl.app.SDLActivity
import org.libsdl.app.SDLControllerManager
import org.libsdl.app.SDLSurface
import java.util.concurrent.CountDownLatch

/** When the on-screen controls show. */
enum class TouchControls(val title: String) {
    AUTOMATIC("Automatic"), ON("On"), OFF("Off");

    companion object {
        private const val KEY = "touchControls"
        fun read(from: SharedPreferences) = entries.firstOrNull { it.name == from.getString(KEY, null) } ?: AUTOMATIC
        fun write(value: TouchControls, to: SharedPreferences) = to.edit().putString(KEY, value.name).apply()
    }
}

/**
 * The game. SDL2 draws it in its own surface, and this app's views lie over that: the on-screen
 * controls, the gear button and the settings. The game's side is `host.c`.
 */
class GameActivity : SDLActivity() {
    private lateinit var overlay: FrameLayout
    private lateinit var controls: ControlsView
    private lateinit var gear: ImageButton
    private val hideGear = Runnable { gear.visibility = View.GONE }
    private lateinit var inputs: InputManager
    private val inputsChanged = object : InputManager.InputDeviceListener {
        override fun onInputDeviceAdded(deviceId: Int) = showControls()
        override fun onInputDeviceRemoved(deviceId: Int) = showControls()
        override fun onInputDeviceChanged(deviceId: Int) = showControls()
    }
    private var panel: SettingsPanel? = null

    /** The game's thread waits for this while the settings show. */
    @Volatile private var waiting: CountDownLatch? = null
    @Volatile private var ending = false
    @Volatile private var settingsChanged = false

    val preferences: SharedPreferences get() = getSharedPreferences("app", MODE_PRIVATE)

    private external fun nativeTouchButtons(held: Int)
    private external fun nativeWantSettings()
    private external fun nativeSideInsets(left: Float, right: Float)

    override fun onCreate(savedInstanceState: Bundle?) {
        GameFolder(this).prepare()
        super.onCreate(savedInstanceState)
        if (mBrokenLibraries) return
        controls = ControlsView(this, ::nativeTouchButtons, ::showGear)
        gear = ImageButton(this).apply {
            setImageResource(R.drawable.gear)
            contentDescription = "Settings"
            isFocusable = false
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.argb(140, 0, 0, 0))
            }
            setOnClickListener { nativeWantSettings() }
        }
        overlay = FrameLayout(this)
        overlay.addView(controls, MATCH_PARENT, MATCH_PARENT)
        overlay.addView(gear, FrameLayout.LayoutParams(dp(52), dp(52), Gravity.TOP or Gravity.END))
        mLayout.addView(overlay, MATCH_PARENT, MATCH_PARENT)
        overlay.setOnApplyWindowInsetsListener { _, insets -> insets.also(::keepClear) }
        overlay.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> overlay.rootWindowInsets?.let(::keepClear) }
        inputs = getSystemService(InputManager::class.java)
        inputs.registerInputDeviceListener(inputsChanged, null)
        showControls()
        showGear()
    }

    override fun createSDLSurface(context: android.content.Context) = super.createSDLSurface(context).also { surface: SDLSurface ->
        surface.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) = Unit
            override fun surfaceDestroyed(holder: SurfaceHolder) = Unit
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = tellFrameRate(holder.surface)
        })
    }

    /** The pictures a second that the game shows. */
    @Volatile private var frameRate = 60f

    /**
     * The system can keep a game at 60 on a faster screen, so the game has to ask for 120, and only
     * the default kind of request can raise the screen's rate. With 60, the fixed kind lets the
     * system show each frame equally long.
     */
    private fun tellFrameRate(surface: Surface) {
        if (Build.VERSION.SDK_INT < 30 || !surface.isValid) return
        surface.setFrameRate(frameRate, if (frameRate > 60f) Surface.FRAME_RATE_COMPATIBILITY_DEFAULT else Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE)
    }

    /**
     * The game calls this at its start (`Host_AskFor120` in `host.c`), on its own thread, with
     * what the setting says. Returns whether the screen can show 120 pictures a second.
     */
    @Suppress("unused", "DEPRECATION")
    fun askFor120(on: Boolean): Boolean {
        val can = windowManager.defaultDisplay.supportedModes.any { it.refreshRate > 100f }
        frameRate = if (on && can) 120f else 60f
        runOnUiThread { tellFrameRate(mSurface.holder.surface) }
        return can
    }

    fun dp(size: Int) = (size * resources.displayMetrics.density).toInt()

    /** Keeps the buttons and the game's hearts clear of the camera in the screen. */
    private fun keepClear(insets: WindowInsets) {
        val cutout = if (Build.VERSION.SDK_INT >= 28) insets.displayCutout else null
        val safe = if (Build.VERSION.SDK_INT >= 28 && cutout != null) {
            Rect(cutout.safeInsetLeft, cutout.safeInsetTop, cutout.safeInsetRight, cutout.safeInsetBottom)
        } else Rect()
        if (controls.safe != safe) controls.safe = safe
        (gear.layoutParams as FrameLayout.LayoutParams).let {
            if (it.rightMargin != safe.right + dp(20) || it.topMargin != safe.top + dp(20)) {
                it.rightMargin = safe.right + dp(20)
                it.topMargin = safe.top + dp(20)
                gear.post { gear.requestLayout() }
            }
        }
        if (overlay.width > 0) nativeSideInsets(safe.left.toFloat() / overlay.width, safe.right.toFloat() / overlay.width)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) return
        // A swipe from the edge shows the system's bars for a moment.
        if (Build.VERSION.SDK_INT >= 30) {
            window.insetsController?.apply {
                systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                hide(WindowInsets.Type.systemBars())
            }
        }
        panel?.takeFocus()
    }

    /** The gear shows for a few seconds at the start and after each touch. */
    private fun showGear() {
        gear.removeCallbacks(hideGear)
        gear.visibility = View.VISIBLE
        gear.postDelayed(hideGear, 4000)
    }

    /** Shows or hides the on-screen controls, by the player's choice and the controllers. */
    fun showControls() {
        controls.shows = when (TouchControls.read(preferences)) {
            TouchControls.AUTOMATIC -> !hasController()
            TouchControls.ON -> true
            TouchControls.OFF -> false
        }
    }

    /**
     * SDL2 also takes a keyboard with arrow keys for a controller, and some phones have a
     * fingerprint reader that says it is one. A real one has the buttons too.
     */
    private fun hasController() = InputDevice.getDeviceIds().any { id ->
        val device = InputDevice.getDevice(id)
        device != null && !device.isVirtual && device.supportsSource(InputDevice.SOURCE_GAMEPAD) &&
            device.hasKeys(KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_BUTTON_B).all { it }
    }

    /**
     * The game's thread calls this from `host.c` and waits here, so the game stands still. True
     * when the settings changed: the game then starts again to read them.
     */
    @Suppress("unused")
    fun showSettings(@Suppress("UNUSED_PARAMETER") show: Boolean): Boolean {
        val done = CountDownLatch(1)
        settingsChanged = false
        waiting = done
        if (ending) return false
        runOnUiThread { if (ending) done.countDown() else openPanel(done) }
        done.await()
        waiting = null
        return settingsChanged
    }

    private fun openPanel(done: CountDownLatch) {
        controls.release()
        gear.visibility = View.GONE
        val settings = GameFolder(this).settings
        val before = settings.text
        mSurface.isFocusable = false
        panel = SettingsPanel(this, settings) {
            settingsChanged = settings.text != before
            overlay.removeView(panel)
            panel = null
            mSurface.isFocusable = true
            mSurface.isFocusableInTouchMode = true
            mSurface.requestFocus()
            done.countDown()
        }.also {
            overlay.addView(it, MATCH_PARENT, MATCH_PARENT)
            it.takeFocus()
        }
    }

    /** Back opens the settings, and closes them page by page. The Home gesture leaves the game. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val open = panel
        // Some controllers send Back for their Select button.
        if (event.keyCode != KeyEvent.KEYCODE_BACK || (open == null && SDLControllerManager.isDeviceSDLJoystick(event.deviceId))) {
            return super.dispatchKeyEvent(event)
        }
        if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) {
            if (open != null) open.back() else nativeWantSettings()
        }
        return true
    }

    override fun onDestroy() {
        // SDL2 waits here for the game's thread, which can wait for the settings.
        ending = true
        waiting?.countDown()
        if (::inputs.isInitialized) inputs.unregisterInputDeviceListener(inputsChanged)
        super.onDestroy()
        Process.killProcess(Process.myPid())
    }
}

/** The look of the main button on both screens. */
fun goldButton(context: android.content.Context): android.graphics.drawable.Drawable {
    val shape = GradientDrawable().apply {
        cornerRadius = 100 * context.resources.displayMetrics.density
        setColor(context.getColor(R.color.gold))
    }
    return android.graphics.drawable.RippleDrawable(ColorStateList.valueOf(0x60FFFFFF), shape, null)
}
