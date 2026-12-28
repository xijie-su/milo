package com.phoneuse.helper

import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import com.phoneuse.i18n.Lang
import com.phoneuse.memory.Lessons
import com.phoneuse.memory.MemorySecrets
import com.phoneuse.model.InputItem
import com.phoneuse.screen.ImageLimits
import com.phoneuse.service.PhoneUseAccessibilityService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** 说给模型听的话：中文用户用中文，别的语言都用英文。 */
internal fun told(zh: String, en: String) = if (Lang.chinese) zh else en

/** 学习模式里看到、听到的，按先后排好；最后整理成给模型看的一段话和几张图。 */
internal class LessonLog(private val now: () -> Long) {
    private class Line(val at: Long, var text: String, var shot: String? = null, var bare: Boolean = false)

    private val lines = ArrayList<Line>()

    /** 包名到应用名。 */
    val apps = LinkedHashMap<String, String>()
    private var inApp = ""
    var lastAt = now()
        private set

    /** 用户动手的次数：一次没有，就没什么可学的。 */
    var hands = 0
        private set

    private fun add(text: String, shot: String? = null, bare: Boolean = false) {
        lastAt = now()
        lines += Line(lastAt, text, shot, bare)
        if (lines.size > MAX_LINES) lines.removeAt(0)
        val shots = lines.filter { it.shot != null }
        // 图太多就隔一张丢一张，开头和结尾都还在。
        if (shots.size > MAX_KEPT) shots.filterIndexed { i, _ -> i % 2 == 1 }.forEach { it.shot = null }
    }

    fun app(pkg: String, name: String) {
        if (pkg == inApp) return
        inApp = pkg
        apps.putIfAbsent(pkg, name)
        add(told("到了「$name」", "Now in \"$name\""))
    }

    /** 手指碰了屏幕；[before] 是碰之前的样子。点到了什么要等 [did] 来说，游戏里不会有。 */
    fun touched(before: String?) {
        hands++
        add(told("碰了一下屏幕", "Touched the screen"), before, bare = true)
    }

    /** 系统报来的动作，和刚才那一下是同一件事，就写在一起。 */
    fun did(what: String) {
        val last = lines.lastOrNull()
        when {
            last != null && last.bare && now() - last.at < SAME_MS -> {
                last.text = what
                last.bare = false
                lastAt = now()
            }
            last?.text == what -> lastAt = now()
            else -> add(what)
        }
    }

    /** 画面自己也会滚（轮播图）：只有刚碰过屏幕的才算人滑的。 */
    fun scrolled() {
        val last = lines.lastOrNull() ?: return
        val swiped = told("滑动", "Swiped")
        if (last.bare && now() - last.at < SAME_MS || last.text == swiped) did(swiped)
    }

    /** 打字一个字报一次，只留最后的样子。 */
    fun typed(field: String, text: String?) {
        val start = if (field.isEmpty()) told("输入", "Typed ") else told("在「$field」里输入", "In \"$field\" typed ")
        val secret = text == null || SECRET_FIELD.containsMatchIn(field) || MemorySecrets.refusal(text) != null
        val what = start + if (secret) told("（保密内容，没看）", "(secret, not looked at)") else "「${text?.take(120)}」"
        // 刚才那几下碰的是键盘，不是步骤。
        while (lines.lastOrNull()?.let { it.bare && now() - it.at < KEYS_MS } == true) lines.removeAt(lines.lastIndex)
        val last = lines.lastOrNull()
        if (last != null && last.text.startsWith(start)) last.text = what else add(what)
    }

    fun said(text: String) = add(told("用户说：", "The user said: ") + text)

    fun message(topic: String, end: String?): InputItem.UserText {
        val bare = lines.filter { it.bare && it.shot != null }
        val shown = (spread(bare, MAX_SHOTS - 1) + spread(lines.filter { !it.bare && it.shot != null }, (MAX_SHOTS - 1 - bare.size).coerceIn(0, 6))).toSet()
        val images = ArrayList<InputItem.UserImage>()
        val text = buildString {
            if (topic.isNotBlank()) append(told("用户说要教的是：", "What the user wants to teach: ")).append(topic).append('\n')
            append(told("经过（图是碰屏幕之前那一刻的画面，对比下一张就知道点了什么）：", "What happened (each picture shows the screen just before the touch; compare it with the next one to see what was tapped):"))
            for (line in lines) {
                append("\n- ").append(line.text)
                if (line in shown) {
                    images += InputItem.UserImage(line.shot!!)
                    append(told("（图", " (picture ")).append(images.size).append(told("）", ")"))
                }
            }
            if (end != null) {
                images += InputItem.UserImage(end)
                append(told("\n- 做完时的画面（图", "\n- The screen when it was done (picture ")).append(images.size).append(told("）", ")"))
            }
        }
        return InputItem.UserText(text, images)
    }

    private fun spread(all: List<Line>, n: Int): List<Line> =
        if (all.size <= n) all else List(n) { all[(it.toLong() * (all.size - 1) / (n - 1).coerceAtLeast(1)).toInt()] }.distinct()

    companion object {
        val SECRET_FIELD = Regex("密码|口令|验证码|安全码|卡号|身份证|password|passcode|\\bpin\\b|verification code|security code|card number|パスワード|暗証番号|認証コード|確認コード|カード番号|비밀번호|인증번호|카드 ?번호|contraseña|clave|código de (?:verificación|seguridad)|mot de passe|code (?:de vérification|secret)|passwort|kennwort|bestätigungscode|kartennummer|парол|код (?:подтверждения|безопасности)|номер карты|كلمة (?:المرور|السر)|رمز التحقق", RegexOption.IGNORE_CASE)
        const val SAME_MS = 1_500L
        const val KEYS_MS = 5_000L
        const val MAX_LINES = 400
        const val MAX_KEPT = 80
        const val MAX_SHOTS = 20
    }
}

/**
 * 学习模式：看着用户自己做一遍。普通应用里，点了哪个按钮由系统报来；游戏没有控件，就靠碰屏幕前的画面和用户嘴上说的。
 * 看到的只在内存里，做完交给用户自己的模型写成做法就丢掉。
 */
internal class Learner(private val service: PhoneUseAccessibilityService, scope: CoroutineScope, val topic: String, now: () -> Long) {
    val log = LessonLog(now)
    private var latest: String? = null
    private val watch: Job = scope.launch {
        while (true) {
            look()?.let { latest = it }
            delay(LOOK_EVERY_MS)
        }
    }

    init {
        service.rootInActiveWindow?.packageName?.toString()?.takeIf { it != service.packageName }?.let { log.app(it, name(it)) }
        service.taught = ::seen
    }

    fun touched() = log.touched(latest)

    suspend fun finish(): InputItem.UserText {
        stop()
        return log.message(topic, look() ?: latest)
    }

    fun stop() {
        watch.cancel()
        service.taught = null
    }

    private suspend fun look(): String? =
        service.controller.screenshot(ImageLimits(maxEdge = 900))?.jpeg?.let { android.util.Base64.encodeToString(it, android.util.Base64.NO_WRAP) }

    private fun seen(e: AccessibilityEvent) {
        val pkg = e.packageName?.toString() ?: return
        if (pkg == service.packageName || pkg == "com.android.systemui") return
        when (e.eventType) {
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> if (pkg == service.rootInActiveWindow?.packageName?.toString()) log.app(pkg, name(pkg))
            AccessibilityEvent.TYPE_VIEW_CLICKED -> label(e)?.let { log.did(told("点「$it」", "Tapped \"$it\"")) }
            AccessibilityEvent.TYPE_VIEW_LONG_CLICKED -> label(e)?.let { log.did(told("长按「$it」", "Pressed and held \"$it\"")) }
            AccessibilityEvent.TYPE_VIEW_SCROLLED -> log.scrolled()
            AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED -> {
                val node = e.source
                val field = (node?.hintText ?: node?.contentDescription)?.toString().orEmpty().take(30)
                log.typed(field, if (e.isPassword || node?.isPassword == true) null else e.text.joinToString(""))
            }
        }
    }

    private fun name(pkg: String): String = runCatching {
        service.packageManager.run { getApplicationLabel(getApplicationInfo(pkg, 0)).toString() }
    }.getOrDefault(pkg)

    private fun label(e: AccessibilityEvent): String? {
        val said = e.contentDescription?.toString()?.takeIf { it.isNotBlank() } ?: e.text.filter { !it.isNullOrBlank() }.joinToString(" ")
        val label = said.ifBlank { e.source?.let { words(it, 0) }.orEmpty() }
        return label.replace(Regex("\\s+"), " ").trim().take(60).ifEmpty { null }
    }

    private fun words(node: AccessibilityNodeInfo, depth: Int): String {
        (node.contentDescription ?: node.text)?.toString()?.takeIf { it.isNotBlank() }?.let { return it }
        if (depth >= 3) return ""
        return (0 until minOf(node.childCount, 8)).mapNotNull { node.getChild(it) }.map { words(it, depth + 1) }.filter { it.isNotBlank() }.take(3).joinToString(" ")
    }

    private companion object {
        const val LOOK_EVERY_MS = 900L
    }
}

/** 学习模式的口令。 */
internal object Teach {
    /** 要教什么；没说就是空串，不是这个口令就是 null。 */
    fun begins(text: String): String? {
        val w = VoiceWords.now
        val said = Spoken.plain(Spoken.unnamed(text))
        val m = w.teach.find(if (Lang.chinese) said else Spoken.trim(said)) ?: return null
        val topic = m.groupValues.drop(1).firstOrNull { it.isNotBlank() } ?: m.groupValues[0].let { (if (Lang.chinese) said else Spoken.trim(said)).substring(m.range.last + 1) }
        return w.topicEdges.replace(topic, "").trim()
    }

    fun ends(text: String) = VoiceWords.now.taught.matches(Spoken.plain(Spoken.trim(Spoken.unnamed(text))))
    fun drops(text: String) = VoiceWords.now.untaught.containsMatchIn(Spoken.plain(Spoken.trim(Spoken.unnamed(text))))
    fun fixes(text: String) = VoiceWords.now.fixes.containsMatchIn(Spoken.plain(Spoken.trim(Spoken.unnamed(text))))
}

/** 看完一遍之后写做法。 */
internal val LESSON_WRITER: String get() = if (Lang.chinese) WRITER_ZH else """You are "Milo", a phone assistant. The user has just done something by hand and wants you to learn it, so that you can do it yourself next time. Below are the actions in order, what the user said meanwhile, and screenshots.
What the user said comes from speech recognition: it may hold misheard words, and other people's talk. Use what makes sense.
${form()}
If you cannot tell at all what was being done, answer only: NOT CLEAR"""

/** 用户听完说哪里不对，照着改。 */
internal val LESSON_FIXER: String get() = if (Lang.chinese) FIXER_ZH else """You are "Milo", a phone assistant. Below are the notes you took and the correction the user has just given. Change what the user says and leave everything else as it is.
${form()}"""

/** 做事时被用户当场纠正过，做成之后把教训记下来。 */
internal val LESSON_FROM_WORK: String get() = if (Lang.chinese) FROM_WORK_ZH else """You are "Milo", a phone assistant. You have just finished something, and the user spoke up while you were at it. First judge whether anything the user said will be useful later: that you did something wrong, which button to press, whom to look for, a rule to follow.
If it was only hurrying, praise, small talk, asking how it goes, or a change for this one time, answer only: NOTHING TO NOTE
If something is worth keeping, write down the right way to do this, so that next time you start the way the user wants.
${form()}"""

private fun form(): String = Lessons.heads().let { h ->
    """Write in ${Lang.name}, in exactly this form and nothing else. Keep the headings as they are:
${h.name}: what this is called, at most six words
${h.also}: three to six short ways the user might call it, separated by commas; only names of exactly this, nothing general such as "open such an app"
${h.steps}:
1. On which screen, what to tap (the words on the button; without words, what it looks like and in which part of the screen), and what appears then
2. ...
${h.done}: what shows that it worked
${h.careful}: rules the user gave, and when to stop and ask; "-" if there are none

Rules:
- Write only what was seen and what the user said; where something was not clear, write "look for it on the screen" and invent nothing.
- What is always tapped, pressed or chosen the same way is written exactly as done this time (which number, which option, which group). Only what plainly differs each time (today's date, the text to send, the word to search) becomes 【date】 and the like; when unsure, write it as done this time.
- No coordinates.
- Leave out slips, trial and error, and steps that have nothing to do with it.
- Payments, passwords, verification codes and transfers become "stop and let the user do it"."""
}

private const val FORM_ZH = """按下面的格式写，别的都不要写：
名字：八个字以内，这件事叫什么
别的说法：用户平时可能怎么叫这件事，三到六个短词，用、隔开；只写专指这件事的，不写“打开某某应用”这类笼统的
步骤：
1. 在哪个画面，点什么（写按钮上的字；没有字就写长什么样、在画面哪一块），点完会看到什么
2. ……
做完的样子：看到什么就算办成了
注意：用户口头交代的规矩、什么情况要停下来问；没有就写“无”

规矩：
- 只写看到的和用户说的；没看清的地方写“看图找”，不要编。
- 固定要点的、要按的、要选的照这次做的原样写清楚（按哪个数字、选哪一项、发到哪个群）。只有明摆着每次都不一样的（今天的日期、要发的正文、要搜的词）才写成【日期】这样；拿不准就照这次的写。
- 不写坐标。
- 误点、来回试错、跟这件事无关的步骤去掉。
- 付款、密码、验证码、转账这类步骤写成“停下来，让用户自己来”。"""

private const val WRITER_ZH = """你是手机助理“米洛”。用户刚刚亲手做了一遍，要你学会，以后你自己照着做。下面是按先后记下的动作、用户边做边说的话和截图。
用户说的话是语音识别出来的，可能有同音错字，也可能混进旁人的话，挑有用的听。
$FORM_ZH
如果根本看不出在做什么，只回答：没看懂"""

private const val FIXER_ZH = """你是手机助理“米洛”。下面是你记下的一份做法，和用户刚说的更正。照用户说的改好，没提到的原样留着。
$FORM_ZH"""

private const val FROM_WORK_ZH = """你是手机助理“米洛”。你刚做成一件事，中途用户插过话。先判断用户的话里有没有以后还用得上的东西：指出你做错了、说明该点哪个、该找谁、有什么规矩。
只是催促、夸奖、闲聊、问进度，或只改了这一次的内容，就只回答三个字：不用记
有用得上的，才把这件事的正确做法记下来，下次一开始就按用户说的来。
$FORM_ZH"""
