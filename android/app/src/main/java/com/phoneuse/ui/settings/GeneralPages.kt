package com.phoneuse.ui.settings

import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import android.widget.Toast
import com.phoneuse.ui.collectNow
import com.phoneuse.ui.theme.secretary
import com.phoneuse.ui.theme.Secretary
import com.phoneuse.ui.theme.Portrait
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Alignment
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.background
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.runtime.LaunchedEffect
import kotlinx.coroutines.delay
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.phoneuse.BuildConfig
import com.phoneuse.agent.AnswerLength
import com.phoneuse.agent.Personalization
import com.phoneuse.app.AppGraph
import com.phoneuse.app.ControlSpeed
import com.phoneuse.app.ReadAloud
import com.phoneuse.app.VoiceTone
import com.phoneuse.app.VoiceTones
import com.phoneuse.i18n.Lang
import com.phoneuse.helper.CalledName
import com.phoneuse.i18n.cn
import com.phoneuse.usage.DeveloperNote
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import com.phoneuse.ui.theme.PuRadio
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.runtime.collectAsState
import com.phoneuse.app.FontSize
import com.phoneuse.app.QuietHours
import com.phoneuse.app.SettingsStore
import com.phoneuse.app.ThemeMode
import com.phoneuse.i18n.tr
import com.phoneuse.ui.chat.DeleteDialog
import com.phoneuse.ui.theme.BodyText
import com.phoneuse.ui.theme.MonoStyle
import com.phoneuse.ui.theme.PuDialog
import com.phoneuse.ui.theme.PuIcons
import com.phoneuse.ui.theme.Segmented
import com.phoneuse.ui.theme.pu
import kotlinx.coroutines.launch

/** "맞춤 설정": how it talks to you and what it knows about you. Memory has its own tab. */
@Composable
internal fun PersonalPage(settings: SettingsStore, memory: MemorySettings, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val scope = rememberCoroutineScope()
    var styleDialog by remember { mutableStateOf(false) }
    var aboutDialog by remember { mutableStateOf(false) }
    SettingsPage(tr("Personalization", "맞춤 설정"), onBack, modifier) {
        Section(tr("How it talks", "말하는 방식"))
        Group {
            NavRow(PuIcons.Chat, tr("Tone and name", "말투와 호칭"), null, sub = styleSummary(memory.personalization), onClick = { styleDialog = true }, first = true, anchor = "personal.style")
            NavRow(
                PuIcons.Person, tr("Tell me about you", "나에 대해 알려주기"), null,
                sub = memory.personalization.about.trim().ifEmpty { tr("Job, where you live, interests", "직업, 사는 곳, 관심사") },
                onClick = { aboutDialog = true }, anchor = "personal.about",
            )
        }
    }
    if (styleDialog) StyleDialog(memory.personalization, onSave = { p -> scope.launch { settings.setPersonalization(p) } }, onDismiss = { styleDialog = false })
    if (aboutDialog) AboutDialog(memory.personalization.about, onSave = { text ->
        scope.launch { settings.setPersonalization(memory.personalization.copy(about = text)) }
    }, onDismiss = { aboutDialog = false })
}

/** "폰 조작": what always asks, what asks unless turned off, the side button and the speed. */
@Composable
internal fun PhoneControlPage(settings: SettingsStore, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val scope = rememberCoroutineScope()
    val confirmSend by settings.confirmSend.collectNow(true)
    val assistAction by settings.assistAction.collectNow(SettingsStore.DEFAULT_ASSIST_ACTION)
    val speed by settings.controlSpeed.collectNow(ControlSpeed.NORMAL)
    val handsOff by settings.handsOff.collectNow(false)
    var choice by remember { mutableStateOf<Choice?>(null) }
    var asking by remember { mutableStateOf(false) }
    SettingsPage(tr("Phone control", "폰 조작"), onBack, modifier) {
        Section(tr("Always protected", "항상 보호"))
        Group {
            // Money, security and deletion are the user's always-confirm scope.
            LockRow(PuIcons.Card, tr("Confirm before payments and transfers", "결제 · 송금 전 확인"), first = true, anchor = "control.locks")
            LockRow(PuIcons.Lock, tr("You enter passwords yourself", "비밀번호 입력은 직접"))
            if (!handsOff) LockRow(PuIcons.Trash, tr("Confirm before deleting", "삭제 전 확인"))
        }
        Section(cn("完全放手"))
        Group {
            SwitchRow(
                PuIcons.Bolt, cn("完全放手"), cn("除了花真钱，别的都直接做，不再一个个问你。游戏里的金币、元宝、点券不算花钱"),
                handsOff, first = true, anchor = "control.handsOff",
            ) { v -> if (v) asking = true else scope.launch { settings.setHandsOff(false) } }
        }
        Section(tr("Asks first", "먼저 물어보기"))
        Group {
            SwitchRow(
                PuIcons.Plane, tr("Confirm before sending messages", "메시지 보내기 전 확인"),
                tr("Asks before sending messages or mail, calling, posting, or changing alarms and wallpaper. A call, alarm or timer you asked for yourself, or a text you dictated word for word, goes ahead without asking. Off: still confirms in tasks that read SMS or outside content", "메시지·메일·전화·게시, 알람·배경화면을 바꾸기 전에 물어봐요. 직접 요청한 전화·알람·타이머와 내용까지 그대로 불러 준 문자는 묻지 않고 진행해요. 꺼도 문자(SMS)나 외부 내용을 읽은 작업에서는 확인해요"),
                confirmSend && !handsOff, first = true, enabled = !handsOff, anchor = "control.confirmSend",
            ) { v -> scope.launch { settings.setConfirmSend(v) } }
        }
        Section(tr("Control", "조작"))
        Group {
            NavRow(PuIcons.Bolt, tr("Control speed", "조작 속도"), label(SPEED_LABELS, speed), onClick = { choice = Choice.SPEED }, first = true, anchor = "control.speed")
            NavRow(PuIcons.Phone, tr("Press and hold side button", "측면 버튼 길게 누르기"), label(ASSIST_LABELS, assistAction), onClick = { choice = Choice.ASSIST }, anchor = "control.assist")
        }
    }
    if (asking) PuDialog(
        cn("以后都不问你了？"), { asking = false }, cn("打开"), { asking = false; scope.launch { settings.setHandsOff(true) } }, danger = true,
    ) {
        BodyText(cn("打开以后，发消息、打电话、删东西、改设置、装应用、登录退出，米洛都直接做，语音和自动任务里也一样。它听错或看错时，没有人替你拦一下。"))
        Spacer(Modifier.size(10.dp))
        BodyText(cn("还会停下来等你的只有两样：花真钱（付款、转账、充值）和输密码。随时能在这里关掉。"))
    }
    when (choice) {
        Choice.ASSIST -> ChoiceDialog(
            tr("Press and hold side button", "측면 버튼 길게 누르기"), ASSIST_LABELS, assistAction, { choice = null },
            note = tr("‘Ideas for this screen’ sends the screen to a light model, which suggests things to do. Nothing happens before you press.", "‘이 화면으로 할 일’은 지금 화면을 가벼운 모델에 보내 할 만한 일을 골라 줘요. 누르기 전에는 아무것도 하지 않아요."),
        ) { v -> scope.launch { settings.setAssistAction(v) } }
        Choice.SPEED -> ChoiceDialog(
            tr("Control speed", "조작 속도"), SPEED_LABELS, speed, { choice = null },
            note = tr("How long it waits for the screen to change. If it keeps mis-tapping on a slow phone or app, try ‘Slow’.", "화면이 바뀌기를 기다리는 시간이에요. 느린 폰이나 앱에서 자꾸 헛누르면 ‘천천히’로 바꿔 보세요."),
        ) { v -> scope.launch { settings.setControlSpeed(v) } }
        else -> Unit
    }
}

/** "알림": quiet hours, and the system's switches for this app's notifications. */
@Composable
internal fun NotificationsPage(settings: SettingsStore, resumeTick: Int, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val quiet by settings.quietHours.collectNow(QuietHours())
    var quietDialog by remember { mutableStateOf(false) }
    val allowed = remember(resumeTick) { Permissions.status(context, PermissionKey.NOTIFICATIONS).granted }
    val reading = remember(resumeTick) { Permissions.status(context, PermissionKey.NOTIFICATION_ACCESS).granted }
    SettingsPage(tr("Notifications", "알림"), onBack, modifier) {
        Group(Modifier.padding(top = 6.dp)) {
            NavRow(PuIcons.Bell, tr("Notification settings", "알림 설정"), if (allowed) tr("On", "켜짐") else tr("Off", "꺼짐"), dot = if (allowed) pu.success else pu.accentText,
                sub = tr("Sound, vibration and which kinds arrive", "소리, 진동, 받을 알림 종류"), onClick = { Permissions.open(context, PermissionKey.NOTIFICATIONS) }, first = true, anchor = "notify.system")
            NavRow(PuIcons.Clock, tr("Quiet hours", "방해하지 않는 시간"), quietLabel(quiet), onClick = { quietDialog = true }, mono = quiet.on, anchor = "notify.quiet")
            NavRow(PuIcons.Lines, tr("Notification access", "알림 읽기"), if (reading) tr("Allowed", "허용됨") else tr("Off", "꺼짐"),
                sub = tr("Summaries of the notifications you get", "받은 알림 요약"), onClick = { Permissions.open(context, PermissionKey.NOTIFICATION_ACCESS) })
        }
    }
    if (quietDialog) ChoiceDialog(
        tr("Quiet hours", "방해하지 않는 시간"), QUIET_OPTIONS.map { it to quietLabel(it) }, if (quiet.on) quiet else QUIET_OPTIONS.first(), { quietDialog = false },
        note = tr("During this time, Milo notifications arrive without sound or vibration.", "이 시간에는 밀로 알림이 소리와 진동 없이 와요."),
    ) { v -> scope.launch { settings.setQuietHours(v) } }
}

/** "음성": the dictation language and wait, reading answers aloud and alarm approval by voice. */
@Composable
internal fun VoicePage(settings: SettingsStore, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val scope = rememberCoroutineScope()
    val voice by settings.voiceLanguage.collectNow(SettingsStore.DEFAULT_VOICE_LANGUAGE)
    val dictationWait by settings.dictationWaitSeconds.collectNow(SettingsStore.DEFAULT_DICTATION_WAIT_SECONDS)
    val readAloud by settings.readAloud.collectNow(false)
    val stay by settings.stayListening.collectNow(30)
    val sameVoice by settings.sameVoiceOnly.collectNow(true)
    val context = LocalContext.current
    val tone by settings.voiceTone.collectNow("")
    val server by VoiceTones.server.collectAsState()
    val locale = java.util.Locale.forLanguageTag(Lang.speechTag)
    var phone by remember { mutableStateOf(emptyList<String>()) }
    LaunchedEffect(Unit) {
        // 手机的念话引擎第一次要起一会儿。
        repeat(6) { if (phone.isEmpty()) { phone = ReadAloud.phoneVoices(context, locale); delay(400) } }
    }
    LaunchedEffect(Unit) {
        val (base, key) = settings.compatibleCredentials()
        VoiceTones.refresh(context, AppGraph.http, base, key)
    }
    val tones = VoiceTones.choices(secretary(), server, phone)
    var choice by remember { mutableStateOf<Choice?>(null) }
    SettingsPage(tr("Voice", "음성"), onBack, modifier) {
        Section(tr("Speaking to it", "말로 부탁하기"))
        Group {
            NavRow(PuIcons.Mic, tr("Speak by voice", "음성으로 말하기"), label(VOICE_LABELS, voice), onClick = { choice = Choice.VOICE }, first = true, anchor = "voice.language")
            NavRow(PuIcons.Clock, tr("Dictation wait time", "받아쓰기 대기 시간"), label(DICTATION_WAIT_LABELS, dictationWait), onClick = { choice = Choice.DICTATION_WAIT }, anchor = "voice.wait")
        }
        Section(cn("喊一次名字之后"))
        Group {
            NavRow(PuIcons.Mic, label(STAY_LABELS, stay), "", onClick = { choice = Choice.STAY }, sub = cn("它答完，在这段时间里接着说就行。说“没事了”就结束。"), first = true, anchor = "voice.stay")
            if (stay > 0) SwitchRow(PuIcons.Person, cn("只听刚才喊它的那个人"), cn("旁边别人说的话它不接。声音只在手机上比对，不存下来。"), sameVoice) { v -> scope.launch { settings.setSameVoiceOnly(v) } }
        }
        Section(tr("It speaks", "읽어 주기"))
        Group {
            NavRow(PuIcons.Chat, cn("音色"), tones.firstOrNull { it.first == tone }?.second ?: tones.first().second, onClick = { choice = Choice.TONE }, sub = cn("点一个就能听到，听着好就留下"), first = true, anchor = "voice.tone")
            SwitchRow(PuIcons.Chat, tr("Read answers aloud", "답 소리 내어 읽기"), tr("Reads the answer when a task finishes", "작업이 끝나면 답을 읽어 줘요"), readAloud, anchor = "voice.readAloud") { v -> scope.launch { settings.setReadAloud(v) } }
        }
    }
    when (choice) {
        Choice.VOICE -> ChoiceDialog(tr("Speak by voice", "음성으로 말하기"), VOICE_LABELS, voice, { choice = null }) { v -> scope.launch { settings.setVoiceLanguage(v) } }
        Choice.DICTATION_WAIT -> ChoiceDialog(
            tr("Dictation wait time", "받아쓰기 대기 시간"), DICTATION_WAIT_LABELS, dictationWait, { choice = null },
            note = tr("How long the mic waits for your first word. In the chat box and the floating panel it also waits this long through a pause.", "마이크가 첫마디를 기다리는 시간이에요. 채팅 입력창과 플로팅 패널에서는 말하다 멈췄을 때도 이만큼 기다려요."),
        ) { seconds -> scope.launch { settings.setDictationWaitSeconds(seconds) } }
        Choice.STAY -> ChoiceDialog(cn("喊一次名字之后"), STAY_LABELS, stay, { choice = null }) { v -> scope.launch { settings.setStayListening(v) } }
        Choice.TONE -> ToneDialog(tones, tone, { choice = null; ReadAloud.stop() }) { v ->
            scope.launch { settings.setVoiceTone(v) }
            ReadAloud.speak(context, VoiceTones.sample(context), Lang.speechTag, VoiceTone.parse(v))
        }
        else -> Unit
    }
}

/** 选音色：点一个就存下并念一句给你听，不关窗，可以一个个试。 */
@Composable
private fun ToneDialog(tones: List<Pair<String, String>>, now: String, onDismiss: () -> Unit, onPick: (String) -> Unit) {
    PuDialog(cn("音色"), onDismiss, tr("Close", "닫기"), onDismiss, dismiss = null) {
        Column(Modifier.selectableGroup()) {
            for ((id, label) in tones) Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).selectable(id == now, role = Role.RadioButton) { onPick(id) }
                    .heightIn(min = 46.dp).padding(horizontal = 4.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(label, Modifier.weight(1f).padding(end = 12.dp), fontSize = 15.sp, lineHeight = 20.sp, fontWeight = if (id == now) FontWeight.SemiBold else FontWeight.Normal, color = pu.text)
                PuRadio(id == now)
            }
        }
    }
}

/** "화면 표시": theme and text size, each chosen right on the page. */
@Composable
internal fun DisplayPage(settings: SettingsStore, theme: ThemeMode, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val scope = rememberCoroutineScope()
    val fontSize by settings.fontSize.collectNow(FontSize.DEFAULT)
    SettingsPage(tr("Display", "화면 표시"), onBack, modifier) {
        Section(tr("Your secretary", "비서"))
        AnchoredSegment("display.secretary") { SecretaryPicker() }
        Section(tr("Theme", "테마"))
        AnchoredSegment("display.theme") { Segmented(THEME_OPTIONS, theme, { scope.launch { settings.setThemeMode(it) } }) }
        Section(tr("Text size", "글자 크기"))
        AnchoredSegment("display.font") { Segmented(FONT_LABELS, fontSize, { scope.launch { settings.setFontSize(it) } }) }
    }
}

/** 四张头像一行，点谁就是谁；悬浮球和各页面的头像马上跟着换。 */
@Composable
internal fun SecretaryPicker(large: Boolean = false) {
    val context = LocalContext.current
    val now = secretary()
    // Four in a row on the narrowest phones too: the portraits shrink, they are never squeezed into ovals.
    BoxWithConstraints(Modifier.fillMaxWidth()) {
    val portrait = minOf(if (large) 76.dp else 60.dp, maxWidth / PER_ROW - 6.dp)
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
    for (row in Secretary.entries.chunked(PER_ROW)) Row(Modifier.fillMaxWidth()) {
        for (who in row) {
            val on = who == now
            Column(
                Modifier.weight(1f).clip(RoundedCornerShape(16.dp)).background(if (on) pu.accentSoft else Color.Transparent)
                    .selectable(on, role = Role.RadioButton) { Secretary.choose(context, who) }.padding(top = 14.dp, bottom = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Portrait(who, portrait, ring = if (on) pu.accent else pu.line)
                Text(who.label, Modifier.padding(top = 7.dp), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (on) pu.accentText else pu.text, maxLines = 1)
                Text(who.about, fontSize = 11.5.sp, color = pu.textSub, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
    NameField(now, if (large) 8.dp else 0.dp)
    }
    }
}

/** 给 [who] 改名字：边敲边生效，喊的、它自称的都是新名字；空着就是原名。 */
@Composable
private fun NameField(who: Secretary, side: androidx.compose.ui.unit.Dp) {
    val context = LocalContext.current
    var typed by remember(who) { mutableStateOf(Secretary.givenTo(who)) }
    Column(Modifier.fillMaxWidth().padding(start = side, end = side, top = 10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(cn("怎么称呼"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = pu.textSub)
        com.phoneuse.ui.routines.Field(typed, { typed = it.take(CalledName.LONGEST); Secretary.rename(context, who, typed) }, who.born, Modifier.fillMaxWidth())
        Text(cn("喊“{0}”就答应，喊“米洛”也行。换了人，就喊那个人的名字。").replace("{0}", who.label), fontSize = 13.sp, lineHeight = 18.sp, color = pu.textSub)
        when (CalledName.trouble(who.label)) {
            CalledName.Trouble.SHORT -> cn("名字太短，容易听不准。两三个字最好。")
            CalledName.Trouble.EVERYDAY -> cn("这是平时常说的词，聊天时说到它也会答应。")
            null -> null
        }?.let { Text(it, fontSize = 13.sp, lineHeight = 18.sp, color = pu.danger) }
    }
}

private const val PER_ROW = 4

/** A control that is not a row, still found by search: it scrolls into view the same way. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun AnchoredSegment(anchor: String, content: @Composable () -> Unit) {
    val requester = remember { BringIntoViewRequester() }
    val target = LocalSettingsTarget.current
    if (target == anchor) LaunchedEffect(anchor) {
        delay(120)
        requester.bringIntoView()
    }
    Box(Modifier.bringIntoViewRequester(requester)) { content() }
}

/** "고급": tools for looking into how a run went, and experimental features (off by default). */
@Composable
internal fun AdvancedPage(settings: SettingsStore, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var diagnosticControls by remember { mutableStateOf(com.phoneuse.chat.diagnosticsEnabled(context)) }
    val geminiLive by settings.geminiLive.collectNow(false)
    SettingsPage(tr("Advanced", "고급"), onBack, modifier) {
        Group(Modifier.padding(top = 6.dp)) {
            SwitchRow(PuIcons.Gear, tr("Show diagnostic controls", "진단 도구 표시"),
                tr("Record masked tool details for new steps and preview one run before saving.", "새 단계의 도구 정보를 가려서 기록하고 한 작업씩 미리 보고 저장해요."), diagnosticControls, first = true, anchor = "advanced.diagnostics") {
                com.phoneuse.chat.setDiagnostics(context, it)
                diagnosticControls = it
            }
            NavRow(PuIcons.Gear, tr("App info in Android settings", "Android 앱 정보"), null, onClick = { Permissions.openAppDetails(context) },
                sub = tr("Storage, battery use, force stop", "저장공간, 배터리 사용량, 강제 종료"))
        }
        Section(tr("Experimental features", "실험 기능"))
        Group {
            SwitchRow(PuIcons.Mic, tr("Gemini Live (experimental)", "Gemini Live (실험)"),
                tr("Experimental: may change or stop working. Adds it to the chat's ⋯ menu.", "실험 기능이라 바뀌거나 잘 안 될 수 있어요. 대화 화면 ⋯ 메뉴에 나와요."),
                geminiLive, first = true, anchor = "advanced.geminiLive") { v -> scope.launch { settings.setGeminiLive(v) } }
        }
    }
}

/** "앱 정보": the version and the bundled libraries. */
@Composable
internal fun AboutPage(onOpenLicenses: () -> Unit, onBack: () -> Unit, modifier: Modifier = Modifier) {
    var writing by rememberSaveable { mutableStateOf(false) }
    SettingsPage(tr("About", "앱 정보"), onBack, modifier) {
        Text(com.phoneuse.i18n.Lang.milo, Modifier.fillMaxWidth().padding(top = 16.dp), fontSize = 20.sp, color = pu.text, textAlign = TextAlign.Center)
        Text(tr("An open-source AI that uses your phone for you", "폰을 대신 써 주는 오픈소스 AI"), Modifier.fillMaxWidth().padding(top = 2.dp, bottom = 10.dp), fontSize = 13.sp, color = pu.textSub, textAlign = TextAlign.Center)
        Group {
            SettingRow(PuIcons.Info, tr("Version", "버전"), anchor = "about.version") { ValueText(BuildConfig.VERSION_NAME, mono = true, chevron = false) }
            NavRow(PuIcons.Chat, tr("Write to the developer", "개발자에게 의견 보내기"), null, sub = cn("好用不好用、想要什么，直接告诉做它的人"), onClick = { writing = true }, anchor = "about.note")
            NavRow(PuIcons.File, tr("Open-source licenses", "오픈소스 라이선스"), null, sub = tr("Libraries bundled in this app", "이 앱에 들어 있는 라이브러리"), onClick = onOpenLicenses, anchor = "about.licenses")
        }
    }
    if (writing) LetterDialog { writing = false }
}

/** A note to the developer: what is written, how to answer, and what became of it. */
@Composable
private fun LetterDialog(onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var text by rememberSaveable { mutableStateOf("") }
    var contact by rememberSaveable { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var result by rememberSaveable { mutableStateOf<DeveloperNote.Result?>(null) }
    val sent = result == DeveloperNote.Result.SENT
    PuDialog(tr("Write to the developer", "개발자에게 의견 보내기"), onDismiss, if (sent) cn("好") else if (sending) cn("正在发…") else cn("发送"), {
        if (sent) onDismiss() else {
            sending = true
            scope.launch {
                result = DeveloperNote.send(context.applicationContext, text, contact)
                sending = false
            }
        }
    }, dismiss = if (sent) null else tr("Cancel", "취소"), confirmEnabled = sent || text.isNotBlank() && !sending) {
        if (!sent) {
            FieldBox(
                text, { text = DeveloperNote.cut(it, DeveloperNote.LONGEST); result = null },
                cn("哪里好用，哪里不好用，还想要什么"), cn("留言"), singleLine = false, minHeight = 130.dp, fill = pu.sunken,
            )
            Text(
                "${DeveloperNote.length(text)} / ${DeveloperNote.LONGEST}",
                Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 8.dp, end = 4.dp),
                style = MonoStyle, fontSize = 12.5.sp, color = pu.textSub, textAlign = TextAlign.End,
            )
            FieldBox(contact, { contact = DeveloperNote.cut(it, DeveloperNote.LONGEST_CONTACT) }, cn("想要回复就留一个，微信、邮箱都行，可以不填"), cn("联系方式"), fill = pu.sunken)
        }
        BodyText(
            when (result) {
                DeveloperNote.Result.SENT -> cn("收到了，谢谢你。明天可以再写一条。")
                DeveloperNote.Result.TOO_MANY -> cn("今天已经写过了，明天再来。")
                DeveloperNote.Result.FAILED -> cn("没发出去。检查一下网络，再点一次“发送”。")
                null -> cn("直接送到开发者的服务器，一起带上的只有设备种类、版本号和界面语言。每天一条，最多 500 字。别写密码和病情。")
            },
            Modifier.padding(top = 12.dp), if (result == DeveloperNote.Result.FAILED) pu.danger else pu.textSub,
        )
    }
}

/** "개인정보와 데이터": how long chats are kept, exporting them, and deleting everything. */
@Composable
internal fun PrivacyPage(
    settings: SettingsStore,
    onOpenExport: () -> Unit,
    onOpenPermissions: () -> Unit,
    onDeleteAll: suspend () -> String,
    countExpired: suspend (Int) -> Int,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val retention by settings.retentionDays.collectNow(0)
    var retentionDialog by remember { mutableStateOf(false) }
    var deleteAllDialog by remember { mutableStateOf(false) }
    // A shorter retention that would delete conversations at once: (days, how many) until confirmed.
    var shorten by remember { mutableStateOf<Pair<Int, Int>?>(null) }
    SettingsPage(tr("Privacy and data", "개인정보와 데이터"), onBack, modifier) {
        Section(tr("What the AI sees", "AI가 보는 것"))
        Group {
            SettingRow(PuIcons.Screen, tr("The whole screen while it works", "작업 중에는 화면 전체"), sub = tr("Screenshots and the screen's text go to your AI provider only during a task you started", "직접 시작한 작업 중에만 스크린샷과 화면 글자를 AI 제공자에게 보내요"))
            NavRow(PuIcons.Shield, tr("Permissions and keys", "권한과 키"), null, onClick = onOpenPermissions, sub = tr("See and revoke what the app can do", "앱이 할 수 있는 것을 보고 해제해요"))
        }
        Note(tr("The model always sees the whole screen, screenshots included, so it can act reliably.", "정확하게 조작하도록 모델은 항상 화면 전체(스크린샷 포함)를 봐요."))
        Section(tr("Chats", "대화"))
        Group {
            NavRow(PuIcons.Clock, tr("Keep chat history", "대화 기록 보관"), label(RETENTION_LABELS, retention), onClick = { retentionDialog = true }, first = true, anchor = "privacy.retention")
            NavRow(PuIcons.File, tr("Export chats", "대화 내보내기"), tr("JSON · Markdown · Text", "JSON · Markdown · 텍스트"), onClick = onOpenExport)
        }
        Section(tr("Counting users", "사용자 수 세기"))
        val counted by settings.dailyCount.collectNow(true)
        Group {
            SwitchRow(PuIcons.Person, tr("Count me among today's users", "오늘 사용자 수에 나를 포함"),
                tr("Once a day Milo tells its server that one more phone used it, with the app's version and language. No name, no device number, nothing you say or do.",
                    "하루에 한 번, 이 앱을 쓴 휴대폰이 한 대 더 있다고 서버에 알려요. 앱 버전과 언어만 보내고 이름, 기기 번호, 대화나 작업 내용은 보내지 않아요."),
                counted, first = true, anchor = "privacy.count") { v -> scope.launch { settings.setDailyCount(v) } }
        }
        Section(tr("Delete", "삭제"))
        Group {
            SettingRow(PuIcons.Trash, tr("Delete all chats and memory", "모든 대화와 기억 삭제"), color = pu.danger, anchor = "privacy.deleteAll", onClick = { deleteAllDialog = true })
        }
    }
    if (retentionDialog) ChoiceDialog(
        tr("Keep chat history", "대화 기록 보관"), RETENTION_LABELS, retention, { retentionDialog = false },
        note = tr("Chats older than this, counted from the last message, are cleared every day. Deleted chats can't be restored.", "마지막 대화 뒤로 이 기간이 지난 대화는 매일 정리돼요. 지운 대화는 되돌릴 수 없어요."),
    ) { v ->
        scope.launch {
            val shorter = v > 0 && (retention <= 0 || v < retention)
            val count = if (shorter) countExpired(v) else 0
            if (count > 0) shorten = v to count else settings.setRetentionDays(v)
        }
    }
    shorten?.let { (days, count) ->
        PuDialog(
            tr("Delete $count chats?", "대화 ${count}개를 지울까요?", "删除 ${count} 个对话？"),
            { shorten = null },
            tr("Delete and change", "지우고 바꾸기"),
            {
                shorten = null
                scope.launch { settings.setRetentionDays(days) }
            },
            danger = true,
        ) {
            BodyText(tr("Shortening the retention to ‘${label(RETENTION_LABELS, days)}’ deletes $count older chats right away. This can't be undone.", "보관 기간을 ‘${label(RETENTION_LABELS, days)}’로 줄이면 그보다 오래된 대화 ${count}개가 바로 지워져요. 되돌릴 수 없어요.", "将保留时间缩短为「${label(RETENTION_LABELS, days)}」会立即删除 ${count} 个较早的对话，无法撤销。"))
        }
    }
    if (deleteAllDialog) {
        DeleteDialog(
            title = tr("Delete all chats and memory?", "모든 대화와 기억을 지울까요?"),
            body = tr("Saved chats and messages, memories, app tips, 'About me', notification history, routines and usage will all be deleted. ", "저장된 대화와 메시지, 기억, 앱 조작 요령, '나에 대해', 알림 기록, 루틴과 사용량이 전부 지워져요. ") +
                tr("This can't be undone. Sign-ins and keys stay (you can remove them under Permissions).", "되돌릴 수 없어요. 로그인과 키는 남아요(권한 화면에서 해제할 수 있어요)."),
            confirm = tr("Delete all", "모두 삭제"),
            onConfirm = {
                deleteAllDialog = false
                scope.launch {
                    val line = onDeleteAll()
                    Toast.makeText(context, line, Toast.LENGTH_SHORT).show()
                }
            },
            onDismiss = { deleteAllDialog = false },
        )
    }
}

@Composable
internal fun StyleDialog(initial: Personalization, onSave: (Personalization) -> Unit, onDismiss: () -> Unit) {
    var name by rememberSaveable { mutableStateOf(initial.callName) }
    var polite by rememberSaveable { mutableStateOf(initial.polite) }
    var length by rememberSaveable { mutableStateOf(initial.length) }
    PuDialog(tr("Tone and name", "말투와 호칭"), onDismiss, tr("Save", "저장"), {
        onSave(initial.copy(callName = name.trim(), polite = polite, length = length))
        onDismiss()
    }) {
        FieldLabel(tr("Name to call you", "부를 이름"))
        FieldBox(name, { name = it.take(30) }, tr("e.g. Alex", "예: 지민님"), tr("Name to call you", "부를 이름"), fill = pu.sunken)
        FieldLabel(tr("Tone", "말투"))
        Segmented(listOf(true to tr("Formal", "존댓말"), false to tr("Casual", "반말")), polite, { polite = it })
        FieldLabel(tr("Answer length", "답 길이"))
        Segmented(AnswerLength.entries.map { it to it.label }, length, { length = it })
    }
}

@Composable
internal fun AboutDialog(initial: String, onSave: (String) -> Unit, onDismiss: () -> Unit) {
    val c = pu
    var text by rememberSaveable { mutableStateOf(initial) }
    PuDialog(tr("Tell me about you", "나에 대해 알려주기"), onDismiss, tr("Save", "저장"), {
        onSave(text.trim())
        onDismiss()
    }) {
        BodyText(tr("Always used when answering. Write only what you want me to know, like your job, where you live or your interests.", "답할 때 늘 참고해요. 직업, 사는 곳, 관심사처럼 알려주고 싶은 것만 써 주세요."), Modifier.padding(bottom = 12.dp), c.textSub)
        FieldBox(
            text,
            { text = it.take(Personalization.ABOUT_MAX) },
            tr("e.g. I work as a developer in Seattle. I hike on weekends.", "예: 판교에서 개발자로 일해요. 주말엔 등산을 다녀요."),
            tr("About you", "나에 대해"),
            singleLine = false, minHeight = 130.dp, fill = c.sunken,
        )
        Text(
            "${text.length} / ${Personalization.ABOUT_MAX}",
            Modifier.fillMaxWidth().padding(top = 8.dp, end = 4.dp),
            style = MonoStyle, fontSize = 12.5.sp, color = c.textSub, textAlign = TextAlign.End,
        )
    }
}
