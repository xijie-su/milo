package com.phoneuse.usage

import com.phoneuse.model.InputItem
import com.phoneuse.model.ModelClient
import com.phoneuse.model.ModelTurn
import com.phoneuse.model.ToolSpec
import com.phoneuse.model.Usage
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CountedTest {
    private class Fake(val usage: Usage?) : ModelClient {
        override suspend fun next(instructions: String, input: List<InputItem>, tools: List<ToolSpec>, onTextDelta: (String) -> Unit) =
            ModelTurn(text = "ok", calls = emptyList(), usage = usage)
    }

    @Test fun everyAnswerIsCountedOnce() = runTest {
        val seen = mutableListOf<Pair<Int, Int>>()
        val client = Counted(Fake(Usage(900, 40))) { t, ms -> assertTrue(ms >= 0); seen += t.usage!!.inputTokens to t.usage!!.outputTokens }
        client.next("", emptyList(), emptyList()) {}
        client.next("", emptyList(), emptyList(), {}, {})
        assertEquals(listOf(900 to 40, 900 to 40), seen)
    }

    @Test fun anAnswerWithoutTokensStillCountsAsARequest() = runTest {
        val seen = mutableListOf<Usage?>()
        Counted(Fake(null)) { t, _ -> seen += t.usage }.next("", emptyList(), emptyList()) {}
        assertEquals(listOf<Usage?>(null), seen)
    }
}
