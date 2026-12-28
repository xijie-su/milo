package com.phoneuse.service

import android.accessibilityservice.AccessibilityService
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.os.Build
import android.util.Log
import android.view.accessibility.AccessibilityWindowInfo
import androidx.annotation.RequiresApi
import com.phoneuse.screen.Bounds
import java.util.concurrent.Executor
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

/**
 * What the app shows underneath the dock. The dock used to be hidden for every screenshot, so it blinked at every
 * step. Now it stays, and the part of the picture it covers is taken from the windows below it, one by one.
 */
internal class UnderDock(private val executor: Executor) {
    /** Windows that gave no picture of their own (a game that does not answer): the dock is hidden for those. */
    private val mute = LinkedHashSet<Int>()

    /** The picture under [area] (screen pixels), or null when it can only be had by hiding the dock. */
    suspend fun picture(s: AccessibilityService, area: Rect): Bitmap? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE || area.isEmpty) return null
        val windows = try {
            s.windows
        } catch (_: RuntimeException) {
            return null
        }
        val below = windows
            .filter { it.type != AccessibilityWindowInfo.TYPE_ACCESSIBILITY_OVERLAY }
            .map { it to Rect().also(it::getBoundsInScreen) }
            .filter { (w, r) -> Rect.intersects(r, area) && (w.type != AccessibilityWindowInfo.TYPE_SYSTEM || r.contains(area)) }
            .sortedByDescending { it.first.layer }
        if (below.isEmpty()) return null
        val seen = ArrayList<Pair<Bitmap, Rect>>()
        try {
            for ((w, r) in below) {
                if (w.id in mute) return null
                when (val shot = shoot(s, w.id, r)) {
                    is Shot.Seen -> seen += shot.bitmap to shot.at
                    // The display's own screenshot shows it black too.
                    Shot.Secret -> break
                    Shot.Gone -> return null
                    Shot.Mute -> return null.also { mute(w.id) }
                }
                if (covers(seen.last(), area)) break
            }
            return Bitmap.createBitmap(area.width(), area.height(), Bitmap.Config.ARGB_8888).also { out ->
                out.eraseColor(Color.BLACK)
                val canvas = Canvas(out)
                for ((bitmap, at) in seen.asReversed()) canvas.drawBitmap(bitmap, (at.left - area.left).toFloat(), (at.top - area.top).toFloat(), null)
            }
        } finally {
            seen.forEach { it.first.recycle() }
        }
    }

    private fun mute(id: Int) {
        mute += id
        while (mute.size > 32) mute.remove(mute.first())
    }

    /** Nothing further down shows through: the window has the whole area, and no see-through pixel in it. */
    private fun covers(shot: Pair<Bitmap, Rect>, area: Rect): Boolean {
        val (bitmap, at) = shot
        if (!at.contains(area)) return false
        for (i in 0..8) for (k in 0..4) {
            val x = area.left - at.left + (area.width() - 1) * i / 8
            val y = area.top - at.top + (area.height() - 1) * k / 4
            if (Color.alpha(bitmap.getPixel(x, y)) < 250) return false
        }
        return true
    }

    private sealed interface Shot {
        class Seen(val bitmap: Bitmap, val at: Rect) : Shot
        data object Secret : Shot
        data object Gone : Shot
        data object Mute : Shot
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private suspend fun shoot(s: AccessibilityService, id: Int, bounds: Rect): Shot = withTimeoutOrNull(TIMEOUT_MS) {
        suspendCancellableCoroutine { cont ->
            s.takeScreenshotOfWindow(id, executor, object : AccessibilityService.TakeScreenshotCallback {
                override fun onSuccess(screenshot: AccessibilityService.ScreenshotResult) {
                    val buffer = screenshot.hardwareBuffer
                    val shot = try {
                        val hw = Bitmap.wrapHardwareBuffer(buffer, screenshot.colorSpace)
                        val at = pictureAt(Bounds(bounds.left, bounds.top, bounds.right, bounds.bottom), buffer.width, buffer.height)
                        val copy = if (at == null) null else hw?.copy(Bitmap.Config.ARGB_8888, false)
                        hw?.recycle()
                        if (copy == null || at == null) Shot.Mute else Shot.Seen(copy, Rect(at.left, at.top, at.right, at.bottom))
                    } catch (_: Throwable) {
                        Shot.Mute
                    } finally {
                        buffer.close()
                    }
                    if (cont.isActive) cont.resume(shot) else (shot as? Shot.Seen)?.bitmap?.recycle()
                }

                override fun onFailure(errorCode: Int) {
                    if (errorCode != AccessibilityService.ERROR_TAKE_SCREENSHOT_SECURE_WINDOW) Log.i(TAG, "window picture: error $errorCode")
                    if (cont.isActive) {
                        cont.resume(
                            when (errorCode) {
                                AccessibilityService.ERROR_TAKE_SCREENSHOT_SECURE_WINDOW -> Shot.Secret
                                AccessibilityService.ERROR_TAKE_SCREENSHOT_INVALID_WINDOW, AccessibilityService.ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT -> Shot.Gone
                                else -> Shot.Mute
                            },
                        )
                    }
                }
            })
        }
    } ?: Shot.Mute

    companion object {
        private const val TAG = "PhoneUse"
        private const val TIMEOUT_MS = 600L

        /** The most a window's picture may be larger than the window on each side: room for its shadow. */
        private const val SHADOW_PX = 160

        /** Where a [width] x [height] picture of the window at [bounds] lies on the screen; null when it cannot be that window as shown. */
        fun pictureAt(bounds: Bounds, width: Int, height: Int): Bounds? {
            val w = bounds.right - bounds.left
            val h = bounds.bottom - bounds.top
            val x = (width - w) / 2
            val y = (height - h) / 2
            if (width < w || height < h || x > SHADOW_PX || y > SHADOW_PX) return null
            return Bounds(bounds.left - x, bounds.top - y, bounds.left - x + width, bounds.top - y + height)
        }
    }
}
