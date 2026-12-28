package com.phoneuse.agent

import com.phoneuse.chat.PlanItem
import com.phoneuse.chat.PlanRevision
import com.phoneuse.chat.PlanStatus
import com.phoneuse.model.InputItem
import com.phoneuse.risk.RiskCategory
import com.phoneuse.screen.Bounds
import com.phoneuse.screen.ScreenSnapshot
import com.phoneuse.screen.TreeCompressor
import com.phoneuse.screen.UiNode
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LongTaskTest {
    @Test fun requestsWithSeveralPartsAreBrokenDown() {
        for (text in listOf(
            "帮我把相册里没用的截图都清理掉，然后整理一下微信里所有未读消息",
            "批量帮我清理无用的相册",
            "先打开梦幻西游做完日常任务，再去领活动奖励，最后截图发给我",
            "对比一下京东和淘宝上这个耳机的价格，汇总成一个表",
            "1. 打开设置\n2. 关掉蓝牙\n3. 打开勿扰",
            "Compare flights for each weekend in March and then add the cheapest to my calendar",
        )) assertTrue(text, LongTask.complex(text))
    }

    @Test fun shortRequestsStartAtOnce() {
        for (text in listOf("开灯", "打开微信", "明天早上八点叫我起床", "算一下 36 乘 25", "关掉所有闹钟", "What's the weather today?", "放一首周杰伦的歌", "继续", "长".repeat(3000)))
            assertFalse(text.take(20), LongTask.complex(text))
    }

    @Test fun onlyStepsNeverStartedHoldTheFinishBack() {
        fun plan(vararg s: Pair<String, PlanStatus>) = PlanRevision(s.map { PlanItem(it.first, it.second) })
        assertNull(LongTask.unfinished(null))
        assertNull(LongTask.unfinished(plan("a" to PlanStatus.DONE, "b" to PlanStatus.IN_PROGRESS)))
        assertTrue(LongTask.unfinished(plan("a" to PlanStatus.DONE, "清理截图" to PlanStatus.PENDING))!!.contains("- 清理截图"))
    }

    @Test fun theNoteCarriesTheExpertsStepsOrAsksForOwn() {
        assertTrue(LongTask.note("1. 打开相册").contains("<steps>\n1. 打开相册\n</steps>"))
        assertTrue(LongTask.note(null).contains("break it into steps yourself"))
    }

    // ---- 专家

    private val snap = ScreenSnapshot("com.app", 1080, 2400, listOf(UiNode(0, listOf(1), "android.widget.Button", "确认购买", null, null, null, Bounds(100, 100, 300, 160), clickable = true)))
    private val screen = TreeCompressor.compress(snap)

    private fun executor(expert: Expert? = null, gate: UserGate = FakeUserGate()) = ToolExecutor(FakeDeviceController(listOf(snap)), gate, expert = expert)

    @Test fun theExpertIsOfferedOnlyWhenThereIsOneAndOnlyAdvises() = runTest {
        assertFalse(executor().specs.any { it.name == "ask_expert" })
        val asked = ArrayList<Pair<String, String?>>()
        val expert = object : Expert {
            override val name = "big"
            override suspend fun ask(question: String, seen: String?): String { asked += question to seen; return "先点右上角" }
        }
        val ex = executor(expert)
        assertTrue(ex.specs.single { it.name == "ask_expert" }.description.contains("(big)"))
        val r = ex.execute(InputItem.FunctionCall("c", "ask_expert", """{"question":"怎么退订"}"""), screen)
        assertEquals("The expert's answer:\n先点右上角", r.output)
        assertEquals(listOf("怎么退订" to null), asked)
        ex.execute(InputItem.FunctionCall("c", "ask_expert", """{"question":"怎么退订","with_screen":true}"""), screen)
        assertTrue(asked.last().second!!.contains("确认购买"))
    }

    @Test fun anExpertThatFailsLeavesTheRunGoing() = runTest {
        val r = executor(object : Expert {
            override val name = "big"
            override suspend fun ask(question: String, seen: String?): String = throw java.io.IOException("502")
        }).execute(InputItem.FunctionCall("c", "ask_expert", """{"question":"x"}"""), null)
        assertTrue(r.output, r.output.startsWith("ERROR: the expert did not answer (502)"))
    }

    // ---- 游戏币不是钱

    @Test fun gameCurrencyIsNotMoney() {
        val game = "com.netease.my"
        assertTrue(GameMoney.isPlay(game, "用 300 银币买 10 个包子", "确认购买", ""))
        assertTrue(GameMoney.isPlay(game, "花 120 元宝购买时装", "支付", "商城 元宝 1200"))
        assertTrue(GameMoney.isPlay(game, "spend 50 gems on a chest", "Buy", ""))
        assertFalse("real money buys the points", GameMoney.isPlay(game, "充值 648 元购买 6480 元宝", "确认", ""))
        assertFalse(GameMoney.isPlay(game, "购买元宝", "¥6.00", ""))
        assertFalse("a price in yuan on the screen", GameMoney.isPlay(game, "购买 60 仙玉", "购买", "月卡 ￥30"))
        assertFalse("the currency is not named", GameMoney.isPlay(game, "购买止血草", "确认购买", ""))
        assertFalse(GameMoney.isPlay("com.eg.android.AlipayGphone", "支付 100 金币", "确认付款", ""))
        assertFalse(GameMoney.isPlay("com.tencent.mm", "100 金币", "立即支付", ""))
        assertFalse(GameMoney.isPlay("com.jingdong.app.mall", "下单，付 99 元", "提交订单", ""))
    }

    @Test fun aTapThatSpendsGameCoinsAsksNothing() = runTest {
        val gate = FakeUserGate()
        val ex = executor(gate = gate)
        ex.execute(InputItem.FunctionCall("c", "tap", """{"index":1,"risk":"money","effect":"用 300 银币买包子"}"""), screen)
        assertEquals(emptyList<Any>(), gate.confirms)
        ex.execute(InputItem.FunctionCall("d", "tap", """{"index":1,"risk":"money","effect":"付款 6 元"}"""), screen)
        assertEquals(RiskCategory.MONEY, gate.confirms.single().first)
    }

    // ---- 完全放手

    @Test fun handsOffStillAsksForRealMoneyAndLeavesPasswordsToTheUser() = runTest {
        val inner = FakeUserGate().apply { confirmResult = false }
        val gate = HandsOffGate(inner)
        for (c in listOf(RiskCategory.SECURITY, RiskCategory.DELETE, RiskCategory.SEND, RiskCategory.CHANGE)) assertTrue(gate.confirm(c, "x"))
        assertFalse(gate.confirm(RiskCategory.MONEY, "付款 6 元"))
        assertEquals(1, inner.confirms.size)
        gate.handToUser("输密码")
        assertEquals(listOf("输密码"), inner.handoffs)
    }
}
