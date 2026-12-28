package com.phoneuse.connectors

import com.phoneuse.agent.ActionFact
import com.phoneuse.agent.FakeUserGate
import com.phoneuse.risk.RiskCategory
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ComputerToolsTest {
    private val server = MockWebServer()
    private val gate = FakeUserGate()

    /** The real tool only talks https, so requests to its made-up address are sent on to the local test server. */
    private val http = OkHttpClient.Builder().addInterceptor { chain ->
        val r = chain.request()
        chain.proceed(r.newBuilder().url(server.url(r.url.encodedPath)).build())
    }.build()
    private val tools = ComputerTools(http, { "https://ai.test/ai/v1/" to "k" })

    @After fun tearDown() = server.shutdown()

    private fun json(body: String) = MockResponse().setBody(body)
    private fun args() = JsonObject(mapOf("computer" to JsonPrimitive("台式机"), "task" to JsonPrimitive("算 17 乘 23")))
    private fun sent(): String = server.takeRequest().body.readUtf8()

    @Test fun handsOverTheTaskAndWaits() = runBlocking {
        server.enqueue(json("""{"state":"running","id":2614291086900001}"""))
        server.enqueue(json("""{"state":"done","id":2614291086900001,"result":"391"}"""))
        val out = tools.call(args(), gate)
        assertEquals("台式机 finished: 391", out.output)
        val first = server.takeRequest()
        assertEquals("Bearer k", first.getHeader("Authorization"))
        assertEquals("/ai/v1/computers", first.path)
        assertTrue(first.body.readUtf8().contains("\"task\":\"算 17 乘 23\""))
        assertTrue(sent().contains("\"id\":2614291086900001"))
        assertTrue(gate.confirms.isEmpty())
    }

    @Test fun onlyTheUsersAnswerIsSentBack() = runBlocking {
        for (allowed in listOf(true, false)) {
            gate.confirms.clear()
            gate.confirmResult = allowed
            server.enqueue(json("""{"state":"confirm","id":7,"confirm":{"id":"c1","summary":"按 ⌘+删除键"}}"""))
            server.enqueue(json("""{"answered":true}"""))
            server.enqueue(json("""{"state":"${if (allowed) "done" else "stopped"}","id":7,"result":"好"}"""))
            val out = tools.call(args(), gate)
            assertEquals(allowed, out.fact != ActionFact.Failed)
            assertEquals(!allowed, out.output.contains("Do not send this task again"))
            assertEquals(RiskCategory.DELETE, gate.confirms.single().first)
            assertTrue(gate.confirms.single().second.contains("按 ⌘+删除键"))
            sent()
            val answer = sent()
            assertTrue(answer, answer.contains("\"confirm_id\":\"c1\"") && answer.contains("\"approved\":$allowed"))
            sent()
        }
    }

    @Test fun stoppingHereStopsItThere() = runBlocking {
        server.enqueue(json("""{"state":"running","id":7}"""))
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE))
        server.enqueue(json("""{"state":"stopped"}"""))
        val job = launch { tools.call(args(), gate) }
        while (server.requestCount < 2) delay(20)
        job.cancelAndJoin()
        sent(); sent()
        assertTrue(sent().contains("\"op\":\"stop\""))
    }

    @Test fun anErrorIsReported() = runBlocking {
        server.enqueue(json("""{"error":"台式机的米洛正在忙别的事"}"""))
        val out = tools.call(args(), gate)
        assertEquals(ActionFact.Failed, out.fact)
        assertTrue(out.output.contains("正在忙"))
    }

    @Test fun offeredOnlyWhenTheServerHasComputers() = runBlocking {
        var clock = 0L
        val timed = ComputerTools(http, { "https://ai.test/ai/v1" to "k" }, { clock })
        server.enqueue(MockResponse().setResponseCode(404))
        assertTrue(timed.computers().isEmpty())
        clock = 61_000
        server.enqueue(json("""{"devices":[{"name":"笔记本","ready":true},{"name":"台式机","ready":false}]}"""))
        assertEquals(listOf("笔记本", "台式机"), timed.computers())
        assertEquals(2, server.requestCount)
        clock += 11 * 60_000
        server.enqueue(MockResponse().setResponseCode(502)) // the laptop sleeps: still offered, the call will say why
        assertEquals(listOf("笔记本", "台式机"), timed.computers())
        assertTrue(ComputerTools(http, { "http://127.0.0.1:18310/v1" to "k" }).computers().isEmpty())
        assertTrue(ComputerTools(http, { "https://ai.test/v1" to "" }).computers().isEmpty())
        assertEquals(3, server.requestCount)
        assertFalse(timed.spec(listOf("笔记本")).description.isEmpty())
    }
}
