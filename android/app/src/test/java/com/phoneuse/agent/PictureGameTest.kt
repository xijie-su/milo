package com.phoneuse.agent

import com.phoneuse.model.InputItem
import com.phoneuse.model.ModelClient
import com.phoneuse.model.ModelTurn
import com.phoneuse.model.ToolSpec
import com.phoneuse.screen.Bounds
import com.phoneuse.screen.ImageLimits
import com.phoneuse.screen.ImageSize
import com.phoneuse.screen.PictureLook
import com.phoneuse.screen.ScreenSnapshot
import com.phoneuse.screen.UiNode
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** 只有画面、没有控件清单的游戏：看图判断变没变、停没停，一手牌连着点完，旧画面攒着一起清。 */
class PictureGameTest {
    private fun look(shade: Int, button: Int = 0) = PictureLook(48, ByteArray(48 * 33) { i -> if (i in 960..1100) button.toByte() else shade.toByte() })
    private val game = ScreenSnapshot("com.game", 2364, 1672, emptyList())

    /** The picture follows [script] by time (virtual), or changes with every touch when there is none. */
    private inner class Game(private val base: FakeDeviceController = FakeDeviceController(listOf(game)), var react: Boolean = true) : DeviceController by base {
        val calls get() = base.calls
        var shade = 10
        override suspend fun tap(x: Int, y: Int): Boolean { if (react) shade += 40; return base.tap(x, y) }
        override suspend fun pictureLook(limits: ImageLimits) = look(shade)
        override suspend fun screenshot(limits: ImageLimits): Screenshot? = base.screenshot(limits)?.let { Screenshot(it.jpeg, ImageSize(1000, 707), look(shade)) }
    }

    private class Script(val seen: MutableList<List<InputItem>> = ArrayList(), val forgotten: MutableList<Set<String>> = ArrayList(), val answer: (Int) -> ModelTurn) : ModelClient {
        override suspend fun next(instructions: String, input: List<InputItem>, tools: List<ToolSpec>, onTextDelta: (String) -> Unit): ModelTurn {
            seen += input.toList()
            return answer(seen.size)
        }
        override fun forgetThinking(callIds: Collection<String>) { forgotten += callIds.toSet() }
    }

    private fun turn(vararg calls: Pair<String, String>, n: Int) =
        ModelTurn(null, calls.mapIndexed { i, (name, args) -> InputItem.FunctionCall("c$n.$i", name, args) }, null)

    private fun tap(n: Int, x: Int = 500) = turn("tap" to """{"x":$x,"y":600}""", n = n)
    private fun finish(n: Int) = turn("finish" to """{"summary":"done"}""", n = n)
    private fun outputs(input: List<InputItem>) = input.filterIsInstance<InputItem.FunctionOutput>().map { it.output }
    private fun notes(input: List<InputItem>) = input.filterIsInstance<InputItem.DeveloperText>().map { it.text }

    @Test fun theSameButtonMayBePressedEveryTurn() = runTest {
        val dev = Game()
        val model = Script { if (it <= 5) tap(it) else finish(it) }
        AgentLoop(model, ToolExecutor(dev, FakeUserGate()), SteeringQueue()).run(emptyList(), "play", observeFirst = true).toList()
        assertEquals(5, dev.calls.count { it.startsWith("tap(") })
        val out = outputs(model.seen.last())
        assertTrue("no note is asked for on every move", notes(model.seen.last()).none { "note_outcome" in it })
        assertTrue(out.toString(), out.none { "no visible change" in it || "Loop" in it || "NOT RUN" in it || "Seen before" in it })
    }

    @Test fun aTouchThatChangesNothingIsStillSaidAndStopped() = runTest {
        val dev = Game(react = false)
        val model = Script { if (it <= 3) tap(it) else finish(it) }
        AgentLoop(model, ToolExecutor(dev, FakeUserGate()), SteeringQueue()).run(emptyList(), "play", observeFirst = true).toList()
        val out = outputs(model.seen.last())
        assertTrue(out[0], "OK (no visible change)" in out[0])
        assertTrue(out[2], "NOT RUN: loop" in out[2])
    }

    @Test fun oldPicturesWaitAndGoAllAtOnce() = runTest {
        val model = Script { if (it <= 6) tap(it, 100 + it) else finish(it) }
        AgentLoop(model, ToolExecutor(Game(), FakeUserGate()), SteeringQueue(), keepPictures = 3).run(emptyList(), "play", observeFirst = true).toList()
        assertEquals(listOf(1, 2, 3, 1, 2, 3, 1), model.seen.map { s -> s.count { it is InputItem.UserImage } })
        // While they wait, each input is the last one with something added: the server goes on from there.
        for (i in listOf(1, 2, 4, 5)) assertEquals(model.seen[i - 1], model.seen[i].take(model.seen[i - 1].size))
        assertEquals("the newest calls keep their thinking", listOf(setOf("c1.0"), setOf("c1.0", "c2.0", "c3.0", "c4.0")), model.forgotten.map { it.filterNot { id -> id.isEmpty() }.toSet() })
    }

    @Test fun theOldWayStaysForOthers() = runTest {
        val model = Script { if (it <= 3) tap(it, 100 + it) else finish(it) }
        AgentLoop(model, ToolExecutor(Game(), FakeUserGate()), SteeringQueue()).run(emptyList(), "play", observeFirst = true).toList()
        assertEquals(listOf(1, 1, 1, 1), model.seen.map { s -> s.count { it is InputItem.UserImage } })
        assertTrue(model.forgotten.isEmpty())
    }

    @Test fun thinkingIsLongAtFirstShortWhilePlayingAndLongAgainWhenStuck() = runTest {
        val dev = Game()
        val pace = Pace()
        val limits = ArrayList<Int?>()
        val model = Script { n ->
            limits += pace.limit()
            dev.react = n !in 3..4
            when (n) {
                1 -> turn("game_plan" to """{"kind":"live","plan":"match three"}""", "tap" to """{"x":101,"y":600}""", n = n)
                in 2..5 -> tap(n, 100 + n)
                else -> finish(n)
            }
        }
        AgentLoop(model, ToolExecutor(dev, FakeUserGate(), pace = pace), SteeringQueue(), pace = pace).run(emptyList(), "play", observeFirst = true).toList()
        // Touches 3 and 4 change nothing, so the fifth answer may think again.
        assertEquals(listOf(Pace.OPENING_THINK, Pace.LIVE_THINK, Pace.LIVE_THINK, Pace.LIVE_THINK, Pace.OPENING_THINK, Pace.LIVE_THINK), limits)
        assertEquals(listOf(Pace.NOTE, Pace.STUCK_NOTE), notes(model.seen.last()).filter { it == Pace.NOTE || it == Pace.STUCK_NOTE })
    }

    @Test fun anotherAppThatOnlyDrawsIsThoughtThroughAsBefore() = runTest {
        val pace = Pace()
        val limits = ArrayList<Int?>()
        val model = Script { limits += pace.limit(); if (it <= 3) tap(it, 100 + it) else finish(it) }
        AgentLoop(model, ToolExecutor(Game(), FakeUserGate(), pace = pace), SteeringQueue(), pace = pace).run(emptyList(), "read it", observeFirst = true).toList()
        assertEquals(listOf(Pace.OPENING_THINK, null, null, null), limits)
    }

    @Test fun anAppWithAListIsNotAGame() = runTest {
        val row = UiNode(0, listOf(0), "Button", "Play", null, null, null, Bounds(0, 100, 500, 200), clickable = true)
        val dev = FakeDeviceController(listOf(ScreenSnapshot("com.app", 1080, 2400, listOf(row))))
        val pace = Pace()
        val model = Script { if (it == 1) tap(it) else finish(it) }
        AgentLoop(model, ToolExecutor(dev, FakeUserGate(), pace = pace), SteeringQueue(), pace = pace).run(emptyList(), "open", observeFirst = true).toList()
        assertNull(pace.limit())
        assertTrue(notes(model.seen.last()).none { it == Pace.NOTE })
    }

    @Test fun oneMoveIsPlayedInOneGo() = runTest {
        val dev = Game()
        val executor = ToolExecutor(dev, FakeUserGate())
        val first = executor.observe().screen
        val cards = """{"actions":[{"tool":"tap","args":{"x":300,"y":600}},{"tool":"tap","args":{"x":340,"y":600}},{"tool":"tap","args":{"x":650,"y":500}}]}"""
        dev.calls.clear()
        val r = executor.execute(InputItem.FunctionCall("b", "batch", cards), first)
        assertEquals(r.output, 3, dev.calls.count { it.startsWith("tap(") })
        // No picture between the touches: the one at the end is what the model gets.
        val touches = dev.calls.subList(dev.calls.indexOfFirst { it.startsWith("tap(") }, dev.calls.indexOfLast { it.startsWith("tap(") })
        assertTrue(touches.toString(), touches.none { it == "screenshot()" })
        assertNotNull(r.screenshot)
    }

    @Test fun severalTouchesInOneAnswerAreOneMove() = runTest {
        val dev = Game()
        val model = Script { n ->
            if (n == 1) turn("tap" to """{"x":300,"y":600}""", "tap" to """{"tool":"tap","args":{"x":340,"y":600}}""", "tap" to """{"x":650,"y":500}""", n = n) else finish(n)
        }
        AgentLoop(model, ToolExecutor(dev, FakeUserGate()), SteeringQueue()).run(emptyList(), "play", observeFirst = true).toList()
        assertEquals(3, dev.calls.count { it.startsWith("tap(") })
        // It reads back as one batch with one result, so the next answer has the right form before it.
        assertEquals(listOf("batch"), model.seen.last().filterIsInstance<InputItem.FunctionCall>().map { it.name })
        assertEquals(1, outputs(model.seen.last()).size)
    }

    @Test fun whereThereIsAListOnlyTheFirstTouchRuns() {
        val two = listOf(InputItem.FunctionCall("a", "tap", """{"index":1}"""), InputItem.FunctionCall("b", "tap", """{"index":2}"""))
        val list = com.phoneuse.screen.TreeCompressor.compress(
            ScreenSnapshot("com.app", 1080, 2400, listOf(UiNode(0, listOf(0), "Button", "Play", null, null, null, Bounds(0, 100, 500, 200), clickable = true))),
        )
        val drawn = com.phoneuse.screen.TreeCompressor.compress(game)
        assertEquals(two, TouchCalls.oneMove(two, list))
        assertEquals(two, TouchCalls.oneMove(two, null))
        val typing = two + InputItem.FunctionCall("c", "type_text", """{"text":"x"}""")
        assertEquals("not only touches", typing, TouchCalls.oneMove(typing, drawn))
        val planned = listOf(InputItem.FunctionCall("p", "game_plan", "{}")) + two
        assertEquals(listOf("game_plan", "batch"), TouchCalls.oneMove(planned, drawn).map { it.name })
    }

    @Test fun aCallWrittenLikeABatchStepIsUnderstood() {
        fun args(json: String, name: String = "tap") = TouchCalls.unwrapped(InputItem.FunctionCall("a", name, json)).argumentsJson
        assertEquals("""{"x":1,"y":2}""", args("""{"tool":"tap","args":{"x":1,"y":2}}"""))
        assertEquals("""{"x":1,"y":2}""", args("""{"args":{"x":1,"y":2}}"""))
        for (odd in listOf("""{"tool":"swipe","args":{"x":1}}""", """{"tool":{},"args":{"x":1}}""", """{"x":1,"args":{"y":2}}""", """{"args":3}""", """{"args":{""")) assertEquals(odd, args(odd))
        assertEquals("""{"args":{"a":1}}""", args("""{"args":{"a":1}}""", "mcp__x__y"))
    }

    /** [at] says how the screen looks at a time; returns how the wait ended and how long it took. */
    private suspend fun kotlinx.coroutines.test.TestScope.watched(at: (Long) -> PictureLook?, run: suspend (PictureSettle) -> Any): Pair<Any, Long> {
        val start = testScheduler.currentTime
        val r = run(PictureSettle({ testScheduler.currentTime }, { kotlinx.coroutines.delay(it) }, look = { at(testScheduler.currentTime - start) }))
        return r to testScheduler.currentTime - start
    }

    @Test fun theWaitEndsWhenThePictureStands() = runTest {
        val before = look(10)
        suspend fun settle(at: (Long) -> PictureLook?) = testScheduler.currentTime.let { s -> watched(at) { it.settle(s, before) } }
        assertEquals("+still" to 645L, settle { look(90) })
        assertEquals("a slow answer is waited for", "+still" to 990L, settle { if (it < 600) look(10) else look(90) })
        assertEquals("+unmoved" to 990L, settle { look(10) })
        assertTrue(settle { look((it / 10 % 200).toInt()) }.let { it.first == "+moving" && it.second <= 1_400L })
        assertEquals("+unseen" to 300L, settle { null })
        assertEquals("things that move by themselves", "+live" to 300L, watched({ look((it / 10 % 200).toInt() + 40) }) { it.settle(testScheduler.currentTime, before, live = true) })
    }

    @Test fun theOthersPlayAndThenItIsMyTurn() = runTest {
        val mine = look(90, button = 200)
        val spot = Pace.Spot(mine, 0.5, 21.0 / 33)
        // The others play at 1 and 2 s; the button is back at 3 s and the picture stands.
        val (back, took) = watched({ if (it < 3_000) look(20 + (it / 1_000 * 30).toInt()) else mine }) { it.awaitTurn(mine = spot::isMine) }
        assertEquals(true, back)
        assertTrue("$took", took in 3_000L..3_700L)
        assertEquals("my turn already", true to 0L, watched({ mine }) { it.awaitTurn(mine = spot::isMine) })
        val (none, gaveUp) = watched({ look(20) }) { it.awaitTurn(mine = spot::isMine) }
        assertEquals(false, none)
        assertTrue("$gaveUp", gaveUp <= 4_000L)
    }

    @Test fun theLastLookOfTheWaitServesTheTurnToo() = runTest {
        val mine = look(90, button = 200)
        var looks = 0
        val s = PictureSettle({ testScheduler.currentTime }, { kotlinx.coroutines.delay(it) }, look = { looks++; mine })
        assertEquals("+still", s.settle(testScheduler.currentTime, look(10)))
        assertTrue(s.awaitTurn(mine = Pace.Spot(mine, 0.5, 21.0 / 33)::isMine))
        assertEquals(2, looks)
    }

    @Test fun aButtonThatNeverComesBackIsDropped() {
        val pace = Pace()
        pace.plan(Pace.Kind.TURNS, Pace.Spot(look(1), 0.5, 0.5))
        assertNotNull(pace.waited(false))
        assertNotNull(pace.spot)
        assertNull(pace.waited(true))
        pace.waited(false)
        assertNotNull(pace.waited(false))
        assertNull(pace.spot)
    }

    @Test fun thePlanNeedsAKindAndAPlaceOnThePicture() = runTest {
        val pace = Pace()
        val executor = ToolExecutor(Game(), FakeUserGate(), pace = pace)
        val screen = executor.observe().screen
        suspend fun plan(args: String) = executor.execute(InputItem.FunctionCall("p", "game_plan", args), screen).output
        assertTrue(plan("""{"kind":"chess","plan":"x"}""").startsWith("ERROR"))
        assertNull(pace.kind)
        assertTrue("that button" in plan("""{"kind":"turns","plan":"x","turn_x":640,"turn_y":500}"""))
        assertNotNull(pace.spot)
        assertEquals("a place off the picture is left out, the plan stays", "OK", plan("""{"kind":"turns","plan":"x","turn_x":640,"turn_y":5000}"""))
        assertNull(pace.spot)
        assertFalse(executor.specs.none { it.name == "game_plan" })
        assertTrue(ToolExecutor(Game(), FakeUserGate()).specs.none { it.name == "game_plan" })
    }
}
