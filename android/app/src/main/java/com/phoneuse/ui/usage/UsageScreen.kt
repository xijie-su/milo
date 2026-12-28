package com.phoneuse.ui.usage

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.phoneuse.app.AuthMode
import com.phoneuse.app.SettingsStore
import com.phoneuse.i18n.Lang
import com.phoneuse.i18n.cn
import com.phoneuse.i18n.tr
import com.phoneuse.ui.theme.Gold
import com.phoneuse.ui.theme.GroupShape
import com.phoneuse.ui.theme.MonoStyle
import com.phoneuse.ui.theme.ScreenBar
import com.phoneuse.ui.theme.card
import com.phoneuse.ui.theme.pu
import com.phoneuse.ui.theme.scrollFade
import com.phoneuse.usage.DayUsage
import com.phoneuse.usage.ModelUsage
import com.phoneuse.usage.RequestKind
import com.phoneuse.usage.UsageStore
import java.time.format.TextStyle
import java.util.Locale

/** Texts of the usage screens; pure so they can be tested. */
object UsageText {
    /** "월"…"일" for past days; the last day is "오늘". */
    fun dayLabel(day: DayUsage, isToday: Boolean): String =
        if (isToday) tr("Today", "오늘") else day.date.dayOfWeek.getDisplayName(TextStyle.SHORT, if (Lang.arabic) Locale.ENGLISH else Lang.locale)

    /** Whole-number shares of each kind adding up to 100 (largest remainder); empty when there are no requests. */
    fun shares(counts: Map<RequestKind, Int>): Map<RequestKind, Int> {
        val total = counts.values.sum()
        if (total <= 0) return emptyMap()
        val raw = RequestKind.entries.associateWith { (counts[it] ?: 0) * 100.0 / total }
        val out = raw.mapValues { it.value.toInt() }.toMutableMap()
        var left = 100 - out.values.sum()
        for (k in raw.entries.sortedByDescending { it.value - it.value.toInt() }.map { it.key }) {
            if (left <= 0) break
            out[k] = out.getValue(k) + 1
            left--
        }
        return out
    }

    val KIND_NAMES get() = mapOf(
        RequestKind.DEVICE to tr("Phone control", "폰 조작"),
        RequestKind.CHAT to tr("Chat", "대화"),
        RequestKind.SEARCH to tr("Search", "검색"),
        RequestKind.ROUTINE to tr("Routines", "루틴"),
    )

    /** 812, 3.4 万, 1.2 亿; 12.3K, 4.5M elsewhere; the same figures as on the computer and the iPhone. */
    fun short(n: Int): String {
        fun cut(v: Double) = if (v >= 100) "%.0f".format(Locale.US, v) else "%.1f".format(Locale.US, v).removeSuffix(".0")
        val (big, small) = if (Lang.chinese) (1e8 to " 亿") to (1e4 to " 万") else if (Lang.korean) (1e8 to "억") to (1e4 to "만") else if (Lang.other == "ja") (1e8 to "億") to (1e4 to "万") else (1e6 to "M") to (1e3 to "K")
        return when {
            n < small.first -> "$n"
            n < big.first * 0.99995 -> cut(n / small.first) + small.second
            else -> cut(n / big.first) + big.second
        }
    }
}

/** Board Usage: the ChatGPT plan's 5-hour and weekly usage, today's tokens and the last 7 days. */
@Composable
fun UsageScreen(
    settings: SettingsStore,
    usage: UsageStore,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = pu
    val version by usage.version.collectAsState()
    val days by produceState(emptyList<DayUsage>(), version) { value = usage.daily(7) }
    val models by produceState(emptyList<ModelUsage>(), version) { value = usage.models(7) }
    val authMode by settings.authMode.collectAsState(null)

    Column(
        modifier
            .fillMaxSize()
            .background(c.bg)
            .windowInsetsPadding(WindowInsets.navigationBars.only(WindowInsetsSides.Bottom)),
    ) {
        ScreenBar(tr("Usage", "사용량"), onBack)
        Column(
            Modifier
                .weight(1f)
                .scrollFade()
                .verticalScroll(rememberScrollState())
                .padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // The plan's usage only applies to ChatGPT sign-in; with an API key only request counts are shown.
            if (authMode == AuthMode.CHATGPT) PlanUsageCard()
            days.lastOrNull()?.let { TodayCard(it) }
            if (days.isNotEmpty()) WeekCard(days)
            ModelsCard(models)
            KindsCard(days)
        }
    }
}

@Composable
private fun CardColumn(label: String, content: @Composable () -> Unit) {
    Column(
        Modifier.fillMaxWidth().card(GroupShape).semantics { contentDescription = label }.padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) { content() }
}

@Composable
private fun CardTitle(text: String, modifier: Modifier = Modifier) =
    Text(text, modifier, fontSize = 13.5.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold, color = pu.textSub)

/** The ChatGPT plan's 5-hour and weekly windows, as its responses last reported them, and the way to the web page. */
@Composable
private fun PlanUsageCard() {
    val c = pu
    CardColumn(tr("ChatGPT plan usage", "ChatGPT 요금제 사용량")) {
        Text(tr("ChatGPT plan usage", "ChatGPT 요금제 사용량"), fontSize = 17.sp, lineHeight = 23.sp, fontWeight = FontWeight.SemiBold, color = c.text)
        PlanUsageBars()
    }
}

/** Today's tokens: the one big number, then what was read, written and how many requests. */
@Composable
private fun TodayCard(today: DayUsage) {
    val c = pu
    CardColumn(tr("Today", "오늘")) {
        CardTitle(tr("Today", "오늘"))
        Row(verticalAlignment = Alignment.Bottom) {
            Text(UsageText.short(today.tokens), Modifier.alignByBaseline(), style = MonoStyle, fontSize = 48.sp, lineHeight = 54.sp, letterSpacing = (-1.2).sp, fontWeight = FontWeight.Bold, color = c.text)
            Text("token", Modifier.alignByBaseline().padding(start = 8.dp), fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = c.textSub)
        }
        Row(Modifier.fillMaxWidth()) {
            Part(tr("Read", "읽음", "读入"), UsageText.short(today.inputTokens), c.accent, Modifier.weight(1f))
            Part(tr("Written", "씀", "写出"), UsageText.short(today.outputTokens), Gold, Modifier.weight(1f))
            Part(tr("Requests", "요청", "问了"), tr("${today.total}", "${today.total}번", "${today.total} 次"), null, Modifier.weight(1f))
        }
    }
}

@Composable
private fun Part(name: String, value: String, dot: Color?, modifier: Modifier) {
    val c = pu
    Column(modifier, verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            if (dot != null) Box(Modifier.size(8.dp).clip(CircleShape).background(dot))
            Text(name, fontSize = 13.sp, lineHeight = 18.sp, color = c.textSub)
        }
        Text(value, style = MonoStyle, fontSize = 19.sp, lineHeight = 25.sp, fontWeight = FontWeight.SemiBold, color = c.text, maxLines = 1)
    }
}

/** The last 7 days: what was read below, what was written on top. */
@Composable
private fun WeekCard(days: List<DayUsage>) {
    val c = pu
    CardColumn(tr("Last 7 days", "최근 7일")) {
        Row {
            CardTitle(tr("Last 7 days", "최근 7일"), Modifier.weight(1f))
            Text(
                UsageText.short(days.sumOf { it.tokens }).let { tr("$it in all", "모두 $it", "共 $it") },
                style = MonoStyle, fontSize = 13.sp, lineHeight = 19.sp, fontWeight = FontWeight.Medium, color = c.textSub,
            )
        }
        Row(Modifier.fillMaxWidth().height(176.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Bottom) {
            val most = days.maxOf { it.tokens }.coerceAtLeast(1)
            days.forEachIndexed { i, d -> DayBar(d, i == days.lastIndex, most, Modifier.weight(1f)) }
        }
    }
}

private val BAR = 130.dp

@Composable
private fun DayBar(d: DayUsage, today: Boolean, most: Int, modifier: Modifier) {
    val c = pu
    val day = UsageText.dayLabel(d, today)
    val label = tr("$day: ${d.inputTokens} read, ${d.outputTokens} written", "$day, 읽음 ${d.inputTokens}, 씀 ${d.outputTokens}", "$day，读入 ${d.inputTokens}，写出 ${d.outputTokens}")
    Column(modifier.clearAndSetSemantics { contentDescription = label }, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
        Text(
            if (d.tokens > 0) UsageText.short(d.tokens) else "",
            style = MonoStyle, fontSize = 10.sp, lineHeight = 14.sp, fontWeight = FontWeight.Medium, color = if (today) c.text else c.textSub, maxLines = 1, softWrap = false,
        )
        Column(Modifier.widthIn(max = 34.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            fun tall(n: Int) = maxOf(3.dp, BAR * (n.toFloat() / most))
            if (d.outputTokens > 0) Box(Modifier.fillMaxWidth().height(tall(d.outputTokens)).background(Gold, RoundedCornerShape(6.dp, 6.dp, 2.dp, 2.dp)))
            if (d.inputTokens > 0) Box(Modifier.fillMaxWidth().height(tall(d.inputTokens)).background(if (today) c.accent else c.accent.copy(alpha = 0.45f), RoundedCornerShape(2.dp, 2.dp, 6.dp, 6.dp)))
            if (d.tokens == 0) Box(Modifier.fillMaxWidth().height(3.dp).background(c.line, CircleShape))
        }
        Text(day, fontSize = 11.5.sp, lineHeight = 16.sp, fontWeight = if (today) FontWeight.SemiBold else FontWeight.Normal, color = if (today) c.text else c.textSub, maxLines = 1, softWrap = false)
    }
}

/** The week by model: which one watches and acts, which one is asked for advice; its tokens, and how fast it answers. */
@Composable
private fun ModelsCard(models: List<ModelUsage>) {
    val c = pu
    if (models.isEmpty()) return
    val title = cn("各个模型")
    CardColumn(title) {
        CardTitle(title)
        val most = models.maxOf { it.tokens }.coerceAtLeast(1)
        for (m in models) {
            val color = if (m.expert) Gold else c.accent
            Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(7.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(if (m.expert) cn("军师") else cn("看屏幕、动手"), fontSize = 12.5.sp, lineHeight = 17.sp, fontWeight = FontWeight.SemiBold, color = color)
                        Text(m.model, fontSize = 15.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold, color = c.text, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
                    }
                    Text(UsageText.short(m.tokens), style = MonoStyle, fontSize = 17.sp, lineHeight = 23.sp, fontWeight = FontWeight.SemiBold, color = c.text)
                }
                Box(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape).background(c.sunken)) {
                    Box(Modifier.fillMaxWidth(maxOf(0.02f, m.tokens.toFloat() / most)).height(6.dp).clip(CircleShape).background(color))
                }
                val read = UsageText.short(m.inputTokens)
                val wrote = UsageText.short(m.outputTokens)
                val used = cn("读入 $read · 写出 $wrote · ${m.count} 次")
                val pace = m.seconds?.let { s ->
                    val each = (if (s < 10) "%.1f" else "%.0f").format(Locale.US, s)
                    " · " + cn("平均 $each 秒一次")
                }.orEmpty()
                Text(used + pace, fontSize = 12.5.sp, lineHeight = 18.sp, color = c.textSub)
            }
        }
    }
}

/** What the week's requests were for. */
@Composable
private fun KindsCard(days: List<DayUsage>) {
    val c = pu
    val counts = RequestKind.entries.associateWith { k -> days.sumOf { it.counts[k] ?: 0 } }
    val shares = UsageText.shares(counts)
    if (shares.isEmpty()) return
    val title = tr("What it was for", "어디에 썼나", "用在哪里")
    CardColumn(title) {
        CardTitle(title)
        for ((k, n) in counts.entries.sortedByDescending { it.value }) {
            if (n == 0) continue
            Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(7.dp)) {
                Row {
                    Text(UsageText.KIND_NAMES.getValue(k), Modifier.weight(1f), fontSize = 15.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold, color = c.text)
                    Text(tr("$n", "${n}번", "$n 次"), style = MonoStyle, fontSize = 15.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold, color = c.text)
                }
                Box(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape).background(c.sunken)) {
                    Box(Modifier.fillMaxWidth(maxOf(0.02f, shares.getValue(k) / 100f)).height(6.dp).clip(CircleShape).background(c.accent))
                }
            }
        }
    }
}
