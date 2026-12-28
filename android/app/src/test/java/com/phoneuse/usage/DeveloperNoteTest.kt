package com.phoneuse.usage

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

class DeveloperNoteTest {
    @Test fun `a note carries what was written and three words`() {
        val o = Json.parseToJsonElement(DeveloperNote.body(" 好用\n\"真的\" ", " 微信 abc ", "1.2.0-debug", "zh")).jsonObject.mapValues { it.value.jsonPrimitive.content }
        assertEquals(mapOf("p" to "android", "v" to "1.2.0", "l" to "zh", "t" to "好用\n\"真的\"", "c" to "微信 abc"), o)
    }

    @Test fun `five hundred letters and never half an emoji`() {
        assertEquals(500, DeveloperNote.length(DeveloperNote.cut("字".repeat(501), DeveloperNote.LONGEST)))
        assertEquals("😀".repeat(2), DeveloperNote.cut("😀".repeat(3), 2))
        assertEquals("短", DeveloperNote.cut("短", 2))
    }

    @Test fun `one a day and a failure may be tried again`() = runBlocking {
        var kept: String? = null
        var posts = 0
        suspend fun send(day: String, answer: Int?) = DeveloperNote.send(day, kept, { kept = it }) { posts++; answer }
        assertEquals(DeveloperNote.Result.FAILED, send("a", null))
        assertEquals(DeveloperNote.Result.FAILED, send("a", 500))
        assertEquals(DeveloperNote.Result.SENT, send("a", 204))
        assertEquals(DeveloperNote.Result.TOO_MANY, send("a", 204))
        assertEquals(3, posts)
        assertEquals(DeveloperNote.Result.TOO_MANY, send("b", 429))
        assertEquals(DeveloperNote.Result.SENT, send("b", 204))
    }

    @Test fun `china goes to beijing`() {
        assertEquals("https://81.70.243.47/milo/v1/note", MiloServer.note("Asia/Shanghai"))
        assertEquals("https://81.70.243.47/milo/v1/used", MiloServer.used("Asia/Urumqi"))
        assertEquals("https://milo-note.43-165-166-145.sslip.io/v1/note", MiloServer.note("Asia/Tokyo"))
        assertEquals("https://milo.43-165-166-145.sslip.io/v1/used", MiloServer.used("Europe/Berlin"))
    }
}
