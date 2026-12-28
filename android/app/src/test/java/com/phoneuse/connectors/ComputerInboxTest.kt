package com.phoneuse.connectors

import com.phoneuse.overlay.DockCard
import com.phoneuse.risk.RiskCategory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CopyOnWriteArrayList

class ComputerInboxTest {
    private val server = MockWebServer()
    private val http = OkHttpClient.Builder().addInterceptor { chain ->
        val r = chain.request()
        chain.proceed(r.newBuilder().url(server.url(r.url.encodedPath)).build())
    }.build()
    private val tools = ComputerTools(http, { "https://ai.test/ai/v1" to "k" })
    private val letters = ConcurrentLinkedQueue<String>()
    private val reports = CopyOnWriteArrayList<String>()
    private val asked = CopyOnWriteArrayList<String>()

    private inner class FakePhone : ComputerInbox.Phone {
        @Volatile var busy: String? = null
        @Volatile var on = false
        @Volatile var card: DockCard? = null
        val began = CopyOnWriteArrayList<String>()
        val answers = CopyOnWriteArrayList<Pair<Long, Boolean>>()
        override fun blocked() = busy
        override fun begin(text: String): Boolean { began += text; on = true; return true }
        override fun running() = on
        override fun stop() { on = false }
        override fun card() = card
        override fun answer(card: Long, yes: Boolean) { answers += card to yes; this.card = null }
    }

    private val phone = FakePhone()
    private val inbox = ComputerInbox(tools, phone) { delay(5) }

    init {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val body = request.body.readUtf8()
                if ("\"op\":\"report\"" in body) {
                    reports += body
                    return MockResponse().setBody("{}")
                }
                asked += body
                val letter = letters.poll()
                if (letter == null) Thread.sleep(20)
                return MockResponse().setBody(letter ?: "{}")
            }
        }
    }

    @After fun tearDown() = server.shutdown()

    private fun serving(body: suspend () -> Unit) = runBlocking {
        val job = launch(Dispatchers.Default) { inbox.serve() }
        try {
            withTimeout(10_000) { body() }
        } finally {
            job.cancelAndJoin()
        }
    }

    private suspend fun until(what: () -> Boolean) {
        while (!what()) delay(10)
    }

    @Test fun doesTheTaskOnceAndSendsTheAnswerBack() = serving {
        repeat(2) { letters += """{"task":{"id":5,"text":"看看电量"}}""" } // the second is the same one again
        until { phone.on }
        assertTrue(tools.serving && tools.computers().isEmpty()) // cannot be handed back
        until { asked.any { "\"doing\":5" in it } }
        assertTrue(inbox.took("还有 80%"))
        phone.on = false
        until { reports.any { "\"done\"" in it } }
        assertTrue(reports.last().contains("还有 80%"))
        assertEquals(listOf("看看电量"), phone.began.toList())
        until { !tools.serving }
        assertFalse(inbox.took("平时说的话")) // the user's own run is read aloud as before
    }

    @Test fun theComputerAnswersASendButNeverAPayment() = serving {
        letters += """{"task":{"id":6,"text":"发给小王"}}"""
        until { phone.on }
        phone.card = DockCard.Confirm(RiskCategory.SEND, "发给小王：你好", 11)
        until { reports.any { "\"confirm\"" in it && "发给小王：你好" in it } }
        letters += """{"answer":{"confirm_id":"11","approved":true}}"""
        until { phone.answers.isNotEmpty() }
        assertEquals(listOf(11L to true), phone.answers.toList())
        val before = reports.size
        phone.card = DockCard.Confirm(RiskCategory.MONEY, "付款 5 元", 12)
        until { reports.size > before }
        letters += """{"answer":{"confirm_id":"12","approved":true}}"""
        until { letters.isEmpty() }
        delay(100)
        assertEquals(1, phone.answers.size)
        assertFalse(reports.any { "付款" in it })
        phone.on = false
        until { reports.any { "\"stopped\"" in it } }
    }

    @Test fun stopsWhenToldAndSaysWhyItCannotStart() = serving {
        phone.busy = "手机锁着屏，解锁后再派"
        letters += """{"task":{"id":7,"text":"看看电量"}}"""
        until { reports.any { "锁着屏" in it } }
        assertTrue(phone.began.isEmpty())
        phone.busy = null
        letters += """{"task":{"id":8,"text":"看看电量"}}"""
        until { phone.on }
        letters += """{"stop":8}"""
        until { !phone.on }
        until { reports.last().contains("\"stopped\"") }
    }
}
