package com.phoneuse.memory

import android.content.res.AssetManager

/**
 * 随程序带的应用说明书（assets/guides/包名.txt）：按钮叫什么、点了会怎样、什么时候要停，从不写坐标。
 * 某次任务第一次来到这个应用时交给模型。主要给游戏用：画面上没有文字控件，全靠看图。
 */
object AppGuides {
    fun read(assets: AssetManager, packageName: String): String? =
        names(packageName).firstNotNullOfOrNull { name ->
            runCatching { assets.open("guides/$name.txt").bufferedReader().use { it.readText() }.trim() }.getOrNull()
        }

    /** 渠道版的包名后面多一截，如 com.netease.my.mi：从长到短依次找。 */
    internal fun names(packageName: String): List<String> {
        val parts = packageName.split('.').filter { p -> p.isNotEmpty() && p.all { it.isLetterOrDigit() || it == '_' } }
        return (parts.size downTo 3).map { parts.take(it).joinToString(".") }
    }
}
