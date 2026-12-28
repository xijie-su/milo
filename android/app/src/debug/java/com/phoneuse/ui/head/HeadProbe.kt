package com.phoneuse.ui.head

import android.content.Context
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.media.ImageReader
import android.os.Looper
import android.os.SystemClock
import java.io.File
import java.io.FileOutputStream

/**
 * 不装、不显示，直接在手机的显卡上离屏画三维头像，存成图片拿回来看：
 * `CLASSPATH=/data/local/tmp/probe.apk app_process / com.phoneuse.ui.head.HeadProbe 输出目录`
 */
object HeadProbe {
    @JvmStatic
    fun main(args: Array<String>) {
        Looper.prepareMainLooper()
        val thread = Class.forName("android.app.ActivityThread")
        val system = thread.getMethod("getSystemContext").invoke(thread.getMethod("systemMain").invoke(null)) as Context
        val app = system.createPackageContext("com.phoneuse", 0)
        Thread {
            val size = 420
            val reader = ImageReader.newInstance(size, size, PixelFormat.RGBA_8888, 3)
            val face = HeadGl.Face(app) {}
            face.motion.speaking = true
            face.motion.tone = 0.6
            face.attach(reader.surface, size, size)
            val people = listOf("yaoguang", "tianxuan", "kaiyang", "yuheng")
            // 四位各画四秒，再快速来回换二十次，看显存放得干不干净。
            for ((n, who) in (people + List(20) { people[it % 4] }).withIndex()) {
                val began = SystemClock.uptimeMillis()
                face.show(who, 1.48f, 0.028f)
                var frames = 0
                var shot = 0
                while (SystemClock.uptimeMillis() - began < if (n < 4) 4000 else 700) {
                    val i = reader.acquireLatestImage()
                    if (i == null) {
                        Thread.sleep(4)
                        continue
                    }
                    if (n < 4 && ++frames % 24 == 10 && shot < 4) {
                        val p = i.planes[0]
                        val b = Bitmap.createBitmap(p.rowStride / p.pixelStride, size, Bitmap.Config.ARGB_8888)
                        b.copyPixelsFromBuffer(p.buffer)
                        FileOutputStream(File(args[0], "$who${shot++}.png")).use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
                    }
                    i.close()
                }
                if (n < 4) println("$who 4 秒画了 $frames 帧")
            }
            println("换了 24 次，画不了=${HeadGl.broken}")
            System.exit(0)
        }.start()
        Looper.loop()
    }
}
