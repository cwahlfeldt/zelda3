package com.tenneytech.zelda3

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlin.concurrent.thread

/** Opens the game. Without the game's data, and without a ROM in the app, it asks for the ROM first. */
class StartActivity : Activity() {
    private lateinit var note: TextView
    private lateinit var choose: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val folder = GameFolder(this)
        if (folder.isReady || folder.installIncluded()) return play()
        setContentView(screen())
    }

    private fun play() {
        startActivity(Intent(this, GameActivity::class.java))
        finish()
    }

    private fun screen(): View {
        fun text(size: Float, color: Int, words: CharSequence) = TextView(this).apply {
            text = words
            textSize = size
            setTextColor(color)
            gravity = Gravity.CENTER
        }
        val gap = (12 * resources.displayMetrics.density).toInt()
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(gap * 3, gap * 2, gap * 3, gap * 2)
        }
        column.addView(text(14f, getColor(R.color.gold), getString(R.string.title_top)).apply { letterSpacing = 0.4f })
        column.addView(text(38f, Color.WHITE, getString(R.string.title)).apply { setTypeface(Typeface.SERIF, Typeface.BOLD) })
        note = text(15f, 0xC0FFFFFF.toInt(), getString(R.string.rom_ask)).apply { setPadding(0, gap, 0, gap) }
        column.addView(note)
        choose = Button(this).apply {
            text = getString(R.string.rom_choose)
            isAllCaps = false
            textSize = 17f
            setTextColor(0xFF332000.toInt())
            background = goldButton(this@StartActivity)
            setPadding(gap * 3, gap, gap * 3, gap)
            setOnClickListener { chooseRom() }
        }
        column.addView(choose, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        return ScrollView(this).apply {
            isFillViewport = true
            fitsSystemWindows = true
            background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, intArrayOf(getColor(R.color.forest), getColor(R.color.night)))
            addView(column)
        }
    }

    @Suppress("DEPRECATION")  // The new way needs a library. This one works on every version.
    private fun chooseRom() {
        // The system has no file type for a ROM, so the picker shows every file.
        val pick = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
        try {
            startActivityForResult(pick, 1)
        } catch (e: ActivityNotFoundException) {
            show(getString(R.string.no_picker))
        }
    }

    @Deprecated("See chooseRom")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val file = data?.data ?: return
        choose.isEnabled = false
        // The file can be in a cloud folder, so the read can take a while.
        thread {
            val problem = GameFolder(applicationContext).install(file)
            runOnUiThread {
                choose.isEnabled = true
                if (problem != null) show(problem) else if (!isDestroyed) play()
            }
        }
    }

    private fun show(problem: String) {
        note.text = problem
        note.setTextColor(0xFFFF8C80.toInt())
    }
}
