package com.tenneytech.zelda3

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.view.MotionEvent
import android.view.View
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * The on-screen controls: a D-pad and the SNES buttons over the game. The layout and the rules
 * are those of `ios/Zelda3/TouchControls.swift`. One view reads all fingers, so a thumb can roll
 * from one button to the next. It covers the game and also gets the touches beside the buttons.
 */
@SuppressLint("ViewConstructor")
class ControlsView(context: Context, private val changed: (Int) -> Unit, private val touched: () -> Unit) : View(context) {
    /** `bit`: the joypad's bit, in the order of `HandleCommand` in `src/main.c`. */
    private class Key(val label: String, val bit: Int) {
        val place = RectF()
    }

    private val keys = listOf(
        Key("", 16), Key("", 32), Key("", 64), Key("", 128),  // up, down, left, right
        Key("X", 512), Key("B", 1), Key("Y", 2), Key("A", 256),
        Key("L", 1024), Key("R", 2048), Key("Select", 4), Key("Start", 8),
    )
    /** The D-pad's eight directions, clockwise from the right. */
    private val directions = intArrayOf(128, 128 or 32, 32, 32 or 64, 64, 64 or 16, 16, 16 or 128)

    /** False: the buttons are away, and a touch only calls [touched]. */
    var shows = true
        set(value) {
            if (field == value) return
            field = value
            release()
            place()
        }

    /** What the camera and the round corners take at the edges. */
    var safe = Rect()
        set(value) {
            field = value
            place()
        }

    /** The width of a round button. The rest of the layout follows from it. */
    private var unit = 0f
    /** The buttons that each finger holds, and the finger that is on the D-pad. */
    private val held = HashMap<Int, Int>()
    private var padFinger = -1
    private var down = 0

    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        color = Color.argb(128, 255, 255, 255)
        strokeWidth = 1.5f * resources.displayMetrics.density
    }
    private val letters = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textAlign = Paint.Align.CENTER
        typeface = Typeface.DEFAULT_BOLD
    }
    private val arrow = Path()

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) = place()

    /** The thumbs' places: at the sides, 28% up the screen, or as low as a small screen needs. */
    private fun place() {
        val left = safe.left.toFloat()
        val right = (width - safe.right).toFloat()
        val bottom = (height - safe.bottom).toFloat()
        val tall = bottom - safe.top
        unit = min(60 * resources.displayMetrics.density, min(tall / 6.5f, (right - left) / 12))
        val padX = left + unit * 1.6f
        val buttonsX = right - unit * 1.6f
        val y = bottom - max(unit * 1.6f, tall * 0.28f)
        fun put(index: Int, x: Float, y: Float, w: Float = 1f, h: Float = 1f) =
            keys[index].place.set(x - unit * w / 2, y - unit * h / 2, x + unit * w / 2, y + unit * h / 2)
        val step = unit * 0.95f
        for ((first, x) in listOf(0 to padX, 4 to buttonsX)) {
            put(first, x, y - step)
            put(first + 1, x, y + step)
            put(first + 2, x - step, y)
            put(first + 3, x + step, y)
        }
        put(8, padX, y - unit * 2.1f, 1.6f, 0.65f)
        put(9, buttonsX, y - unit * 2.1f, 1.6f, 0.65f)
        put(10, padX + unit * 2.4f, bottom - unit * 0.4f, 1.2f, 0.5f)
        put(11, buttonsX - unit * 2.4f, bottom - unit * 0.4f, 1.2f, 0.5f)
        // A thumb on the D-pad must not be the system's gesture for Back.
        if (Build.VERSION.SDK_INT >= 29) {
            systemGestureExclusionRects = if (!shows) emptyList() else listOf(0 to 4, 4 to 8).map { (from, to) ->
                RectF(keys[from].place).apply { keys.subList(from, to).forEach { union(it.place) } }.let { area -> Rect().also(area::roundOut) }
            }
        }
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        if (!shows) return
        for ((index, key) in keys.withIndex()) {
            val box = key.place
            val round = if (index < 4) unit * 0.2f else box.height() / 2
            fill.color = if (down and key.bit != 0) Color.argb(140, 255, 255, 255) else Color.argb(90, 0, 0, 0)
            canvas.drawRoundRect(box, round, round, fill)
            canvas.drawRoundRect(box, round, round, line)
            if (index < 4) {
                drawArrow(canvas, box, index)
            } else {
                letters.textSize = unit * if (index < 10) 0.4f else 0.24f
                canvas.drawText(key.label, box.centerX(), box.centerY() - (letters.ascent() + letters.descent()) / 2, letters)
            }
        }
    }

    private fun drawArrow(canvas: Canvas, box: RectF, index: Int) {
        val size = unit * 0.2f
        arrow.rewind()
        arrow.moveTo(0f, -size)
        arrow.lineTo(size, size * 0.7f)
        arrow.lineTo(-size, size * 0.7f)
        arrow.close()
        canvas.save()
        canvas.translate(box.centerX(), box.centerY())
        canvas.rotate(floatArrayOf(0f, 180f, 270f, 90f)[index])
        canvas.drawPath(arrow, letters)
        canvas.restore()
    }

    private val padX get() = keys[0].place.centerX()
    private val padY get() = keys[2].place.centerY()
    private fun isOnPad(x: Float, y: Float) = hypot(x - padX, y - padY) < unit * 1.7f

    /** The button under the finger, with some space around it. The D-pad has its own rule. */
    private fun button(x: Float, y: Float): Int {
        val near = unit * 0.15f
        return keys.drop(4).firstOrNull {
            x > it.place.left - near && x < it.place.right + near && y > it.place.top - near && y < it.place.bottom + near
        }?.bit ?: 0
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        touched()
        if (!shows) return true
        val index = event.actionIndex
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                if (padFinger < 0 && isOnPad(event.getX(index), event.getY(index))) padFinger = event.getPointerId(index)
                move(event, index)
            }
            MotionEvent.ACTION_MOVE -> for (i in 0 until event.pointerCount) move(event, i)
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                val finger = event.getPointerId(index)
                held.remove(finger)
                if (finger == padFinger) padFinger = -1
            }
            MotionEvent.ACTION_CANCEL -> release()
        }
        tell()
        return true
    }

    private fun move(event: MotionEvent, index: Int) {
        val finger = event.getPointerId(index)
        val x = event.getX(index)
        val y = event.getY(index)
        held[finger] = if (finger != padFinger) {
            button(x, y)
        } else if (hypot(x - padX, y - padY) < unit * 0.25f) {
            0
        } else {
            // The thumb steers from the D-pad's middle, also when it slides off the D-pad.
            directions[(atan2(y - padY, x - padX) / (PI / 4)).roundToInt() and 7]
        }
    }

    /** Lets every button go. */
    fun release() {
        held.clear()
        padFinger = -1
        tell()
    }

    private fun tell() {
        val now = held.values.fold(0) { all, bits -> all or bits }
        if (now == down) return
        down = now
        changed(now)
        invalidate()
    }
}
