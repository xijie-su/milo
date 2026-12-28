package com.phoneuse.memory

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AppGuidesTest {
    @Test
    fun channelBuildsUseTheSameGuide() {
        assertEquals(listOf("com.netease.my.mi", "com.netease.my"), AppGuides.names("com.netease.my.mi"))
        assertEquals(listOf("com.netease.my"), AppGuides.names("com.netease.my"))
        assertEquals("不能借包名读到别处的文件", emptyList<String>(), AppGuides.names("../x"))
    }

    @Test
    fun guidesNeverFixAPosition() {
        // Guides ship with the app or stay in the maintainer's own folder (build.gradle.kts); there may be none.
        val dirs = listOfNotNull(File("src/main/assets/guides"), System.getenv("MILO_PRIVATE")?.let { File(it, "android/assets/guides") })
        val guides = dirs.flatMap { it.listFiles().orEmpty().toList() }
        for (g in guides) {
            val text = g.readText()
            assertFalse(g.name, Regex("""[xy]\s*[=:：]\s*\d|[(（]\s*\d{2,4}\s*[,，]\s*\d{2,4}\s*[)）]|\d+\s*(?:px|像素)""").containsMatchIn(text))
            assertTrue("${g.name} 太长，每一步都要读一遍", text.length < 2_500)
        }
    }
}
