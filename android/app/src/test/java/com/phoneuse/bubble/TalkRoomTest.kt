package com.phoneuse.bubble

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TalkRoomTest {
    /** Fold 外屏（585 高）打字时，整块面板要在键盘上面。 */
    @Test
    fun `the field stays above the keyboard`() {
        for (height in 300..1300 step 5) {
            val keyboard = minOf(330f, height * 0.6f)
            // 标题 44、输入框一行 52、间隔和边 34，再加对话和它的间隔。
            val talk = talkRoom(height.dp, writing = true).value
            val panel = 44 + 52 + 34 + if (talk > 0) talk + 10 else 0f
            assertTrue("$height: $panel", panel <= height - keyboard + 11)
        }
    }

    @Test
    fun `without the keyboard the talk is as tall as before`() {
        assertEquals(264.dp, talkRoom(800.dp, writing = false))
        assertEquals(72.dp, talkRoom(250.dp, writing = false))
    }
}
