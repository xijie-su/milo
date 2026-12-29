package com.phoneuse.helper

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Build
import android.os.SystemClock
import android.util.Log
import com.phoneuse.voice.Speaker
import com.phoneuse.voice.Talker
import com.phoneuse.i18n.Lang
import com.phoneuse.i18n.cn
import com.phoneuse.app.AppGraph
import com.phoneuse.app.ReadAloud
import com.phoneuse.app.Source
import com.phoneuse.assist.VoiceBridge
import com.phoneuse.overlay.DockCard
import com.phoneuse.connectors.ComputerInbox
import com.phoneuse.overlay.OverlayUserGate
import com.phoneuse.risk.RiskCategory
import com.phoneuse.service.PhoneUseAccessibilityService
import com.phoneuse.bubble.FloatingBubble
import com.phoneuse.ui.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * “米洛”：浮在其他应用上面的语音助理，用的是自己的 AI 和自己的语音识别。
 *
 * 平时待命，喊“米洛”才接话：“米洛，打开计算器”一口气说完，或者喊一声等它答应再说。做到一半喊“米洛”改口、补充；
 * 干活时单说“停下”也管用。喊过一次，它每次答完再听 [stay] 这么久，接着说就行；设成 0 就只有刚答应了、刚反问了用户、
 * 或刚点了球那几秒不用喊。这段时间里只听刚才喊它的那个人（[talker]），话再由 [GATEKEEPER] 判断是不是在吩咐它。锁屏、通话、打开本程序时不听。界面用悬浮球。只在主线程使用。
 */
internal object VoiceHelper : FloatingBubble.Actions, Ears.Listener {
    const val NAME = "米洛"
    private const val TAG = "PhoneUse"

    /** 答应之后等人开口的时间。 */
    private const val LISTEN_MS = 8_000L

    /** 反问之后等人回答的时间：要想一想。 */
    private const val ANSWER_MS = 15_000L

    /** 吩咐完接着补充一句，不用再喊名字。 */
    private const val GOING_ON_MS = 5_000L

    /** 隔了这么久再吩咐，就是另一件事了：从新对话开始，也更快。 */
    private const val NEW_TOPIC_MS = 10 * 60_000L

    /** 一次最多教这么久；这么久没动静就当教完了。 */
    private const val LEARN_MAX_MS = 20 * 60_000L
    private const val LEARN_IDLE_MS = 3 * 60_000L

    /** 学会之后多久以内说“不对”，算是在改它。 */
    private const val FIX_MS = 90_000L

    private enum class Mode { AWAKE, STANDBY, MUTED }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val ears = Ears(this)
    private val runner get() = AppGraph.runner

    private val _open = MutableStateFlow(false)
    val open: StateFlow<Boolean> = _open.asStateFlow()
    private val _leaveApp = MutableSharedFlow<Unit>(extraBufferCapacity = 1)

    /** 它在别的应用里干活：本程序退到后面。 */
    val leaveApp: SharedFlow<Unit> = _leaveApp.asSharedFlow()

    private var app: Context? = null
    private var bubble: FloatingBubble? = null
    private var bubbleJob: Job? = null
    private val mode = MutableStateFlow(Mode.STANDBY)

    /** 到这时为止开口的话，不用喊名字。 */
    private var openUntil = 0L
    private var openMs = 0L

    /** 到这时为止还没开始“多听一会儿”：刚答应、刚反问的那几秒。 */
    private var earlyUntil = 0L

    /** 喊一次名字之后，它每次答完再听多久；0 是每句都要喊。 */
    private var stay = 0L
    private var sameVoice = true
    private val talker = Talker()

    /** 上一件事做完的时刻。 */
    private var taskEndedAt = 0L
    private var working = false

    private var conversation: Long? = null
    private var task = ""

    /** 正在收尾时说的话，等这次结束马上办。 */
    private var next: String? = null

    /** 学习模式开着时，正在看用户做。 */
    private var learner: Learner? = null
    private var learnerJob: Job? = null

    /** 刚学会的那一份，和学会的时刻：紧接着说“不对，第二步……”就是在改它。 */
    private var lesson: com.phoneuse.memory.Memory? = null
    private var lessonAt = 0L

    /** 做这件事的途中，用户纠正过的话。 */
    private val corrections = ArrayList<String>()

    /** 已经当场处理掉的那一句（边说边识别时就听出是叫停）。 */
    private var handled = -1

    /** 开头听出喊了名字的那一句；整句再识别时，名字可能写成别的字。 */
    private var namedId = -1

    private var spoken = ""
    private var spokeAt = 0L
    private var troubleAt = 0L

    private fun now() = SystemClock.elapsedRealtime()

    /** 把它现在的名字填进话里。 */
    private fun String.named() = replace("{0}", CalledName.shown)

    /** 必须在本程序有界面显示时调用：系统只在这时允许启动麦克风服务。 */
    fun open(context: Context) {
        val service = PhoneUseAccessibilityService.instance
        if (service == null || !hasMicrophone(context)) {
            val missing = if (service == null) cn("先打开无障碍服务，再点$NAME") else cn("先允许使用麦克风，再点$NAME")
            android.widget.Toast.makeText(context, missing, android.widget.Toast.LENGTH_LONG).show()
            if (context !is MainActivity) openApp(context)
            return
        }
        if (bubble == null) {
            conversation = null
            val shown = FloatingBubble(service, this, CalledName.shown) { ears.level }
            bubble = shown
            _open.value = true
            // 电脑派来的活，答案送回电脑，不在手机上念。
            runner.onVoiceReply = { answer -> if (inbox.took(answer)) scope.launch { bubble?.reply(ReadAloud.plain(answer)) } else scope.launch { replied(answer) } }
            runner.onDone = { done -> scope.launch { learnFromWork(done) } }
            runner.onVoiceAside = { answer -> scope.launch { say(Spoken.aloud(ReadAloud.plain(answer))) } }
            bubbleJob = scope.launch { live(service, shown) }
            app = context.applicationContext.also(HelperService::start)
            scope.launch { com.phoneuse.usage.DailyCount.used(service) }
            shown.notice(cn("现在可以直接说。以后先喊“{0}”，比如“{0}，打开计算器”。").named())
        }
        talker.forget()
        wake()
        _leaveApp.tryEmit(Unit)
    }

    private fun CoroutineScope.live(service: PhoneUseAccessibilityService, shown: FloatingBubble) {
        val free = combine(AppGraph.uiVisible, locked(service), VoiceBridge.activeSession, onCall(service)) { front, locked, typing, call ->
            !front && !locked && typing == null && !call
        }.distinctUntilChanged()
        launch {
            PhoneUseAccessibilityService.connected.first { !it }
            close()
        }
        launch { combine(free, runner.running) { free, task -> free && !task }.collect(shown::setVisible) }
        launch {
            combine(free, HelperService.ready, mode) { free, ready, mode -> free && ready && mode != Mode.MUTED }.distinctUntilChanged().collectLatest { listen ->
                while (listen) {
                    ears.listen()
                    delay(2_000)
                }
            }
        }
        launch {
            mode.collect {
                ears.attentive = it == Mode.AWAKE
                shown.setVoice(it == Mode.AWAKE)
                shown.setResting(if (it == Mode.STANDBY) cn("待命中，喊“{0}”叫我").named() else cn("麦克风已关，点球打开"))
            }
        }
        launch {
            runner.running.collect { running ->
                if (!running && working) {
                    working = false
                    taskEndedAt = now()
                    conversation = runner.activeConversation.value
                }
                val waiting = next
                if (!running && waiting != null) {
                    next = null
                    act(waiting)
                }
            }
        }
        launch {
            ReadAloud.speaking.collect {
                spokeAt = now()
                // 它说完了，才开始等人开口。
                if (!it && mode.value == Mode.AWAKE) {
                    openUntil = maxOf(openUntil, now() + openMs)
                    earlyUntil = maxOf(earlyUntil, now() + minOf(openMs, ANSWER_MS))
                }
            }
        }
        launch { AppGraph.settings.stayListening.collect { stay = it * 1_000L } }
        launch { AppGraph.settings.sameVoiceOnly.collect { sameVoice = it } }
        launch { askAloud() }
        launch { inbox.serve() }
        launch {
            while (true) {
                delay(300)
                if (mode.value == Mode.AWAKE && !ReadAloud.speaking.value && !ears.talking && now() > openUntil) mode.value = Mode.STANDBY
            }
        }
        launch {
            if (kotlinx.coroutines.withTimeoutOrNull(5_000) { HelperService.ready.first { it } } == null) shown.notice(cn("麦克风没开起来，关掉再点一次$NAME。"))
        }
        shown.show(this)
    }

    /** 打电话、微信语音通话时不听。 */
    private fun onCall(context: Context): Flow<Boolean> = callbackFlow {
        val audio = context.getSystemService(AudioManager::class.java)
        fun busy(mode: Int) = mode != AudioManager.MODE_NORMAL
        trySend(busy(audio.mode))
        if (Build.VERSION.SDK_INT >= 31) {
            val listener = AudioManager.OnModeChangedListener { trySend(busy(it)) }
            audio.addOnModeChangedListener(context.mainExecutor, listener)
            awaitClose { audio.removeOnModeChangedListener(listener) }
        } else {
            awaitClose {}
        }
    }

    /** 接下来这一会儿，说话不用先喊名字。 */
    private fun wake(ms: Long = LISTEN_MS, longer: Long = stay) {
        openMs = maxOf(ms, longer)
        openUntil = now() + openMs
        earlyUntil = now() + ms
        mode.value = Mode.AWAKE
    }

    // ---- 听到的话

    override fun soFar(id: Int, text: String, startedAt: Long) {
        scope.launch {
            if (id <= handled || mode.value == Mode.MUTED) return@launch
            if (ownVoice(text, startedAt)) return@launch
            if (Spoken.surelyStop(text) && (runner.running.value || ReadAloud.speaking.value)) {
                handled = id
                halt()
            } else if (Spoken.of(text) is Spoken.Words) {
                bubble?.hearing(text)
            }
        }
    }

    override suspend fun called(id: Int, head: String, startedAt: Long): Boolean = scope.async {
        val mine = !ownVoice(head, startedAt) && when (val words = Spoken.of(head)) {
            null -> false
            is Spoken.Words -> words.named || startedAt <= openUntil || runner.running.value && Spoken.soundsLikeStop(words.text) || Spoken.surelyStop(head)
            Spoken.Rest -> startedAt <= openUntil
            else -> true
        }
        Log.i(TAG, "helper called=$mine")
        if (Log.isLoggable("HelperText", Log.DEBUG)) Log.d("HelperText", "开头：$head")
        if (mine) {
            if (Spoken.named(head)) namedId = id
            soFar(id, head, startedAt)
        }
        mine
    }.await()

    override suspend fun said(id: Int, text: String, startedAt: Long, pcm: ByteArray) {
        val done = scope.launch {
            if (id <= handled) return@launch
            handled = id
            bubble?.heard(keep = decide(text, startedAt, byName = id == namedId, pcm))
        }
        done.join()
    }

    /** 处理一句话；返回它是不是对助理说的。 */
    private suspend fun decide(text: String, startedAt: Long, byName: Boolean, pcm: ByteArray): Boolean {
        if (ownVoice(text, startedAt)) return false.also { Log.i(TAG, "helper heard itself") }
        val words = Spoken.of(text) ?: return false
        val awake = startedAt <= openUntil
        val busy = runner.running.value
        Log.i(TAG, "helper heard ${words.javaClass.simpleName} awake=$awake busy=$busy")
        // The words themselves only when asked for: adb shell setprop log.tag.HelperText DEBUG
        if (Log.isLoggable("HelperText", Log.DEBUG)) Log.d("HelperText", text)
        if (learner != null) return heardWhileLearning(words, text)
        val calling = byName || words is Spoken.Wake || words is Spoken.Words && words.named
        val at = app
        val who = if (at == null || !sameVoice || stay == 0L || !calling && !awake) null else withContext(Dispatchers.Default) { Speaker.printOf(at, pcm) }
        val same = who != null && talker.known && talker.isSame(who)
        if (!calling && words !is Spoken.Stop && !talker.isSame(who)) return false.also { Log.i(TAG, "helper: somebody else, ${talker.likeness(who!!)}") }
        if (calling) talker.learn(who, calling = true)
        when (words) {
            Spoken.Stop -> if (busy || ReadAloud.speaking.value) halt() else return false
            Spoken.Close -> close()
            Spoken.Wake -> {
                wake()
                scope.launch {
                    // 喊完名字紧接着就往下说了，便不插嘴。
                    delay(200)
                    if (!ears.talking) say(cn("我在"))
                }
            }
            Spoken.Rest -> {
                if (!awake) return false
                if (busy) runner.stop()
                openUntil = 0
                mode.value = Mode.STANDBY
                say(cn("好，有事喊{0}").named())
            }
            is Spoken.Words -> {
                if (busy && !answersCard(words.text) && Spoken.soundsLikeStop(words.text)) return true.also { halt() }
                val named = words.named || byName
                if (!named && !awake) return false
                bubble?.hearing(words.text)
                // 接着刚才那句往下说的、明显在改口的，都不用再问；干活时模型正忙，问了也要排队。
                val sure = named || answersCard(words.text) || busy && Spoken.interjects(words.text)
                if (!sure) {
                    val began = now()
                    val state = if (busy) told("正在做事：$task", "working on: $task") else told("刚答应或回答了用户，用户可能接着说", "has just answered the user, who may go on")
                    val verdict = runner.quickAnswer(GATEKEEPER, told("助理现在：$state\n听到：${words.text}", "The assistant now: $state\nHeard: ${words.text}"), if (busy) 20_000 else 2_500)?.trim()?.take(1)
                    Log.i(TAG, "helper gate=$verdict ${now() - began}ms")
                    if (verdict == "N" || verdict == null && (busy || !same && startedAt > earlyUntil)) return false
                    if (verdict == "S") return true.also { halt() }
                }
                if (!calling) talker.learn(who)
                act(words.text)
                if (learner != null) return true
                // 收下了就去做，只多等几秒，看还有没有补充。
                wake(GOING_ON_MS, longer = 0)
                openMs = 0
            }
        }
        return true
    }

    /** 自己念的话又从麦克风进来了：开口时还没念完，字也对得上。念完再回答的“发送”不算。 */
    private fun ownVoice(text: String, startedAt: Long) =
        (ReadAloud.speaking.value || startedAt < spokeAt + 300) && Spoken.isEcho(text, spoken)

    private fun act(text: String) {
        ReadAloud.stop()
        if (runner.running.value) {
            if (answerCard(text)) return
            if (runner.steer(text)) {
                corrections += text
                nod()
            } else {
                next = text
            }
            return
        }
        Teach.begins(text)?.let { return learn(it) }
        if (retune(text)) return
        val taught = lesson
        if (taught != null && now() - lessonAt < FIX_MS && Teach.fixes(text)) return fix(taught, text)
        corrections.clear()
        if (now() - taskEndedAt > NEW_TOPIC_MS) conversation = null
        task = text
        // 先收起来，免得挡住要看的屏幕。
        bubble?.setVisible(false)
        working = runner.send(conversation, text, Source.VOICE)
        if (working) {
            nod()
        } else {
            bubble?.setVisible(true)
            bubble?.notice(cn("没能开始，请再说一次。"))
        }
    }

    /** “换个声音”“换成年轻男声”：不用问模型，当场换，用新声音回一句。 */
    private fun retune(text: String): Boolean {
        val at = app ?: return false
        val (pick, reply) = com.phoneuse.app.VoiceTones.asked(text, com.phoneuse.app.VoiceTones.chosen, com.phoneuse.ui.theme.Secretary.now(at), com.phoneuse.app.VoiceTones.server.value) ?: return false
        scope.launch {
            if (pick != null) {
                com.phoneuse.app.VoiceTones.chosen = pick
                ReadAloud.voice = com.phoneuse.app.VoiceTone.parse(pick)
                AppGraph.settings.setVoiceTone(pick)
            }
            bubble?.reply(reply)
            say(reply)
            wake(ANSWER_MS)
        }
        return true
    }

    /** 想的时候要静几秒，先应一声；人还在往下说就不插嘴。 */
    private fun nod() {
        scope.launch {
            delay(400)
            if (!ears.talking && runner.running.value && !ReadAloud.speaking.value) say(cn("好"))
        }
    }

    // ---- 学习模式

    private fun learn(topic: String) {
        val service = PhoneUseAccessibilityService.instance ?: return
        scope.launch {
            if (!AppGraph.settings.memoryEnabled.first()) {
                bubble?.notice(cn("记忆关着，先到设置里打开“使用记忆”。"))
                return@launch
            }
            if (learner != null || runner.running.value) return@launch
            lesson = null
            val seen = Learner(service, scope, topic, ::now)
            learner = seen
            // 边做边说不用喊名字。
            wake(LEARN_MAX_MS)
            bubble?.setResting(cn("正在学，教完点一下球"))
            bubble?.notice(cn("学习模式：你做一遍，边做边说更好。教完说“学完了”，或者点一下球。"))
            say(cn("好，你做一遍给我看，边做边说。教完说学完了"))
            learnerJob = launch {
                val from = now()
                while (now() - from < LEARN_MAX_MS && now() - seen.log.lastAt < LEARN_IDLE_MS) delay(2_000)
                learned()
            }
        }
    }

    /** 学的时候听到的都是讲解，不当吩咐办。 */
    private fun heardWhileLearning(words: Spoken, heard: String): Boolean {
        val text = (words as? Spoken.Words)?.text
        when {
            words is Spoken.Close -> close()
            Teach.drops(text ?: heard) -> {
                quitLearning()
                bubble?.notice(cn("好，这次不记。"))
                say(cn("好，这次不记"))
            }
            words is Spoken.Stop || words is Spoken.Rest || text != null && Teach.ends(text) -> learned()
            text != null -> {
                learner?.log?.said(text)
                bubble?.hearing(text)
            }
        }
        return true
    }

    private fun quitLearning() {
        learner?.stop()
        learner = null
        learnerJob?.cancel()
        learnerJob = null
        openUntil = 0
        openMs = 0
        if (mode.value == Mode.AWAKE) mode.value = Mode.STANDBY
        bubble?.setResting(cn("待命中，喊“{0}”叫我").named())
    }

    private fun learned() {
        val seen = learner ?: return
        quitLearning()
        if (seen.log.hands == 0) {
            bubble?.notice(cn("没看到你动手，这次没学。"))
            say(cn("没看到你动手，这次没学"))
            return
        }
        scope.launch {
            bubble?.notice(cn("我记一下，稍等。"))
            say(cn("好，我记一下"))
            write(LESSON_WRITER, seen.finish(), seen.log.apps, null)
        }
    }

    private fun fix(old: com.phoneuse.memory.Memory, text: String) {
        scope.launch {
            lessonAt = now()
            bubble?.notice(cn("好，我改一下。"))
            say(cn("好，我改一下"))
            write(LESSON_FIXER, com.phoneuse.model.InputItem.UserText(told("做法：\n${old.text}\n\n用户的更正：$text", "The notes:\n${old.text}\n\nThe user's correction: $text")), emptyMap(), old)
        }
    }

    /** 做成的事里被纠正过，悄悄记下来，下次不再犯。 */
    private suspend fun learnFromWork(done: com.phoneuse.agent.AgentEvent.DeviceTaskDone) {
        val said = corrections.toList()
        corrections.clear()
        if (said.isEmpty() || done.actions.isEmpty()) return
        val account = told("用户要做的：$task\n用户中途说的：\n", "What the user wanted: $task\nWhat the user said meanwhile:\n") + said.joinToString("\n") { "- $it" } +
            told("\n实际做的步骤：", "\nThe steps taken: ") + done.actions.joinToString(" → ").take(2_000) + told("\n结果：", "\nThe result: ") + done.summary
        val name = app?.packageManager?.let { pm -> runCatching { pm.getApplicationLabel(pm.getApplicationInfo(done.packageName, 0)).toString() }.getOrNull() } ?: done.packageName
        write(LESSON_FROM_WORK, com.phoneuse.model.InputItem.UserText(account), mapOf(done.packageName to name), null, quiet = true)
    }

    private suspend fun write(how: String, seen: com.phoneuse.model.InputItem.UserText, apps: Map<String, String>, old: com.phoneuse.memory.Memory?, quiet: Boolean = false) {
        val began = now()
        val answer = runner.study(how, seen)
        val text = answer?.let { com.phoneuse.memory.Lessons.parse(it, apps) }?.let { new ->
            // 改的时候应用没变，原来那行接着用。
            val from = old?.text?.let(com.phoneuse.memory.Lessons::appsLine)
            if (from == null) new else new.lines().toMutableList().apply { add(minOf(2, size), from) }.joinToString("\n")
        }
        Log.i(TAG, "helper lesson ok=${text != null} images=${seen.images.size} ${now() - began}ms")
        if (text == null) {
            if (!quiet) {
                val why = if (answer == null) cn("没连上模型，这次没记住，再教一遍好吗？") else cn("我没看明白，再做一遍，边做边说好吗？")
                bubble?.notice(why)
                say(why)
            }
            return
        }
        val saved = runCatching { keep(text, old) }.onFailure { Log.w(TAG, "lesson not kept: ${it.message}") }.getOrNull()
        if (saved == null) {
            if (!quiet) bubble?.notice(cn("里面有密码或卡号一类的内容，没敢存。"))
            return
        }
        val title = com.phoneuse.memory.Lessons.title(text)
        if (quiet) {
            bubble?.notice(cn("记下了：下次“$title”照你说的来。"))
            return
        }
        lesson = saved
        lessonAt = now()
        bubble?.reply(text)
        say(cn("学会了，${title}，一共${com.phoneuse.memory.Lessons.steps(text)}步。哪里不对现在告诉我"))
        wake(ANSWER_MS)
    }

    /** 同名的换成新的，不攒两份。 */
    private suspend fun keep(text: String, old: com.phoneuse.memory.Memory?): com.phoneuse.memory.Memory? {
        val store = AppGraph.memories
        val howto = com.phoneuse.memory.MemoryKind.HOWTO
        val same = old ?: store.observeOnce().firstOrNull { it.kind == howto && com.phoneuse.memory.Lessons.title(it.text) == com.phoneuse.memory.Lessons.title(text) }
        if (same != null && store.update(same.id, text, howto)) return store.get(same.id)
        return store.get(store.add(com.phoneuse.memory.NewMemory(text, howto)).id)
    }

    override val teach: () -> Unit = { if (learner == null) learn("") else learned() }

    override fun awaitsTap() = learner != null

    override fun touchedOutside() {
        learner?.touched()
    }

    private fun halt() {
        next = null
        ReadAloud.stop()
        if (runner.running.value) {
            // 叫停多半是要换个说法。
            wake()
            runner.stop()
            bubble?.notice(cn("停下了。"))
        }
    }

    // ---- 电脑派来的活

    private val inbox = ComputerInbox(AppGraph.computerTools, object : ComputerInbox.Phone {
        override fun blocked(): String? {
            val service = PhoneUseAccessibilityService.instance ?: return cn("手机的无障碍服务没开")
            return when {
                runner.running.value -> cn("手机的米洛正在忙别的事")
                learner != null -> cn("手机的米洛正在跟用户学东西")
                service.getSystemService(android.app.KeyguardManager::class.java).isKeyguardLocked -> cn("手机锁着屏，解锁后再派")
                !service.getSystemService(android.os.PowerManager::class.java).isInteractive -> cn("手机黑着屏，点亮后再派")
                else -> null
            }
        }

        override fun begin(text: String): Boolean {
            ReadAloud.stop()
            bubble?.notice(cn("电脑派来：$text"))
            task = text
            bubble?.setVisible(false)
            // 话是电脑上的模型转述的，所以要发出去的东西一定先问。
            working = runner.send(null, text, Source.VOICE, suggested = true)
            if (!working) bubble?.setVisible(true)
            return working
        }

        override fun running() = runner.running.value
        override fun stop() = halt()
        override fun card() = overlay()?.state?.value?.card
        override fun answer(card: Long, yes: Boolean) {
            overlay()?.onCardResult?.invoke(card, if (yes) OverlayUserGate.CONFIRM_YES else OverlayUserGate.CONFIRM_NO)
        }
    })

    // ---- 它自己的话

    private fun replied(answer: String) {
        val plain = ReadAloud.plain(answer)
        bubble?.reply(plain)
        say(Spoken.aloud(plain))
        // 反问了用户，就等着听回答；没问，也等着听他接着说。
        if (stay > 0 || plain.trimEnd().lastOrNull() in setOf('？', '?')) wake(ANSWER_MS)
    }

    private fun say(text: String) {
        val service = PhoneUseAccessibilityService.instance ?: return
        spoken = text
        spokeAt = now()
        ReadAloud.speak(service, text, Lang.speechTag)
    }

    override fun unreachable() {
        scope.launch {
            if (now() - troubleAt < 20_000) return@launch
            troubleAt = now()
            bubble?.notice(cn("连不上语音识别服务，请看看网络。"))
        }
    }

    // ---- 做到一半要用户拿主意

    private fun overlay() = PhoneUseAccessibilityService.instance?.overlay

    private suspend fun askAloud() {
        runner.running.collectLatest { running ->
            var seen = -1L
            while (running) {
                val card = overlay()?.state?.value?.card
                if (card != null && card.id != seen) {
                    seen = card.id
                    if (card !is DockCard.HandOff) wake(ANSWER_MS)
                    say(
                        when (card) {
                            is DockCard.Ask -> Spoken.aloud(card.question)
                            is DockCard.HandOff -> cn("这一步要你自己来，弄好了点一下完成")
                            is DockCard.Confirm -> if (card.category == RiskCategory.SEND) cn("要发出去吗？") else cn("这一步要你在屏幕上点一下确认")
                        },
                    )
                }
                delay(200)
            }
        }
    }


    private fun answersCard(text: String): Boolean = when (val card = overlay()?.state?.value?.card.takeIf { runner.running.value }) {
        is DockCard.Ask -> true
        is DockCard.Confirm -> Spoken.no(text) || (card.category == RiskCategory.SEND && Spoken.yes(text))
        else -> false
    }

    /** 发消息可以口头确认；付款、删除、安全这些只能用手点。 */
    private fun answerCard(text: String): Boolean {
        val shown = overlay() ?: return false
        return when (val card = shown.state.value.card) {
            is DockCard.Ask -> shown.onCardResult(card.id, text)
            is DockCard.Confirm -> when {
                Spoken.no(text) -> shown.onCardResult(card.id, OverlayUserGate.CONFIRM_NO)
                card.category == RiskCategory.SEND && Spoken.yes(text) -> shown.onCardResult(card.id, OverlayUserGate.CONFIRM_YES)
                else -> false
            }
            else -> false
        }
    }

    // ---- 球上的操作

    override fun tapped(): Boolean = when {
        learner != null -> true.also { learned() }
        ReadAloud.speaking.value -> true.also { ReadAloud.stop() }
        mode.value != Mode.AWAKE -> true.also {
            talker.forget() // 点球的不一定是刚才那个人。
            wake()
            bubble?.notice(cn("我在听。"))
        }
        else -> false
    }

    override fun toggleVoice() {
        if (mode.value == Mode.MUTED) {
            mode.value = Mode.STANDBY
            bubble?.notice(cn("麦克风开了，喊“{0}”叫我。").named())
        } else {
            openUntil = 0
            mode.value = Mode.MUTED
            bubble?.notice(cn("麦克风关了，点一下球再打开。"))
        }
    }

    override fun submit(text: String) {
        bubble?.said(text)
        if (learner != null) heardWhileLearning(Spoken.of(text) ?: return, text) else act(text)
    }

    override fun stop() = halt()

    override fun openChat() {
        val service = PhoneUseAccessibilityService.instance ?: return
        conversation?.let { MainActivity.open(service, it) } ?: openApp(service)
    }

    override fun openSettings() {
        PhoneUseAccessibilityService.instance?.let(::openApp)
    }

    private fun openApp(context: Context) =
        context.startActivity(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP))

    override fun close() {
        val shown = bubble ?: return
        if (learner != null) quitLearning()
        bubble = null
        next = null
        if (runner.running.value) runner.stop()
        ReadAloud.stop()
        runner.onVoiceReply = null
        runner.onVoiceAside = null
        runner.onDone = null
        _open.value = false
        bubbleJob?.cancel()
        shown.close()
        app?.let(HelperService::stop)
    }
}
