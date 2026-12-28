package com.phoneuse.i18n

import com.phoneuse.agent.FileModule
import com.phoneuse.app.VoiceLanguage
import com.phoneuse.cards.CardActions
import com.phoneuse.chat.HistoryBuilder
import com.phoneuse.model.VisionProfile
import com.phoneuse.screen.CoordinateFormat
import com.phoneuse.phone.AlarmTool
import com.phoneuse.phone.CallTool
import com.phoneuse.phone.ConfirmGate
import com.phoneuse.phone.ConfirmKind
import com.phoneuse.phone.ContactAdder
import com.phoneuse.phone.Recipient
import com.phoneuse.phone.RunTrigger
import com.phoneuse.phone.SmsTool
import com.phoneuse.risk.RiskCategory
import com.phoneuse.ui.chat.confirmCopy
import com.phoneuse.voice.speechLanguageTag
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.time.DayOfWeek
import java.util.Locale

/** 中文界面下，确认弹窗和“只有用户能确认”的判断照样有效。 */
class ChineseTest {
    private var korean = true
    private var chinese = false

    @Before fun zh() { korean = Lang.korean; chinese = Lang.chinese; Lang.korean = false; Lang.chinese = true }
    @After fun restore() { Lang.korean = korean; Lang.chinese = chinese }

    @Test fun language() {
        assertTrue(Lang.isChinese(Locale.SIMPLIFIED_CHINESE))
        assertEquals("zh-CN", Lang.tag)
        assertEquals("AI 模型", tr("AI models", "AI 모델"))
        assertEquals("没有译文就显示英文: no entry", tr("没有译文就显示英文: no entry", "x"))
    }

    @Test fun onlyTheCardsOwnButtonConfirms() {
        val save = CardActions.saveEvent().text
        assertEquals("就按这样保存这个日程", save)
        assertNull(ConfirmGate.refusal(ConfirmKind.EVENT, RunTrigger.CardButton(save), tainted = false))
        assertNull(ConfirmGate.refusal(ConfirmKind.ALBUM, RunTrigger.CardButton("用照片 1, 3 建一个相册"), tainted = false))
        assertNull(ConfirmGate.refusal(ConfirmKind.ALBUM, RunTrigger.CardButton(tr(CardActions.ALBUM_ALL_EN, CardActions.ALBUM_ALL_KO)), tainted = false))
        assertNotNull(ConfirmGate.refusal(ConfirmKind.EVENT, RunTrigger.CardButton("别的按钮"), tainted = false))
        assertNotNull(ConfirmGate.refusal(ConfirmKind.EVENT, RunTrigger.Other, tainted = false))
        assertNotNull(ConfirmGate.refusal(ConfirmKind.EVENT, RunTrigger.CardButton(save), tainted = true))
    }

    @Test fun trashCardListsEveryPath() {
        val s = FileModule.trashSummary(listOf("a", "b", "c", "d", "e", "f", "g"))
        val c = confirmCopy(RiskCategory.DELETE, s)
        assertEquals("把 7 个文件移到回收站？", c.question)
        assertEquals(listOf("a", "b", "c", "d", "e", "还有 2 个"), c.details)
        assertTrue(c.monoDetails)
    }

    @Test fun textAndCallCardsNameTheRecipient() {
        val sms = confirmCopy(RiskCategory.SEND, SmsTool.confirmSummary("10086", "你好"))
        assertEquals("把这条短信发给 10086？", sms.question)
        assertEquals(listOf("你好"), sms.details)
        val call = confirmCopy(RiskCategory.SEND, CallTool.confirmSummary(Recipient.Found("10086", "张三", "张三")))
        assertEquals("拨打 张三？", call.question)
        assertEquals(listOf("10086"), call.details)
        // 别处写的同样文字不能冒充短信确认卡
        assertFalse(confirmCopy(RiskCategory.SEND, "发短信 → 10086\n你好").question.contains("10086"))
    }

    @Test fun alarmTimerContactCards() {
        val a = confirmCopy(RiskCategory.CHANGE, AlarmTool.alarmSummary("07:00", listOf(DayOfWeek.MONDAY, DayOfWeek.FRIDAY), "起床"))
        assertEquals("设置 07:00 的闹钟？", a.question)
        assertEquals(2, a.details.size)
        assertTrue(a.details[0], a.details[0].startsWith("每") && "、" in a.details[0])
        assertEquals("开始 1小时5分钟 计时？", confirmCopy(RiskCategory.CHANGE, AlarmTool.timerSummary(3900, "")).question)
        assertEquals(listOf("张三", "10086"), confirmCopy(RiskCategory.CHANGE, ContactAdder.confirmSummary("张三", "10086")).details)
    }

    @Test fun copiedNotesAreDropped() {
        assertEquals("已点按四个图形。", HistoryBuilder.withoutCopiedNotes("已点按四个图形。\n(수행한 단계: 打开网页; 点按)"))
        assertEquals("好了", HistoryBuilder.withoutCopiedNotes("好了\n(系统备注·执行过的步骤: 点按: 确定)"))
        assertEquals("结果是 2520（对）", HistoryBuilder.withoutCopiedNotes("结果是 2520（对）"))
    }

    @Test fun qwen4NamesPointsInImagePixels() {
        assertEquals(CoordinateFormat.IMAGE_PIXELS, VisionProfile.of("qwen4-35b-a3b").format)
        assertEquals(CoordinateFormat.NORMALIZED_1000, VisionProfile.of("qwen3-vl").format)
    }

    @Test fun dictationListensForChinese() {
        assertEquals("zh-CN", speechLanguageTag(VoiceLanguage.SYSTEM, Locale.forLanguageTag("zh-Hans-CN")))
        assertEquals("ja-JP", speechLanguageTag(VoiceLanguage.SYSTEM, Locale.JAPAN))
    }

    @Test fun moneyAndSecurityCardsAreChinese() {
        assertEquals("确认付款", confirmCopy(RiskCategory.MONEY, "x").kicker)
        assertEquals("确认安全操作", confirmCopy(RiskCategory.SECURITY, "x").kicker)
    }
}
