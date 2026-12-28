package com.phoneuse.ui.chat

import com.phoneuse.app.AppGraph
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.produceState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenu
import android.widget.Toast
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.LifecycleStartEffect
import com.phoneuse.app.ChatCard
import com.phoneuse.chat.MessageRole
import com.phoneuse.files.AttachmentStore
import com.phoneuse.i18n.tr
import com.phoneuse.ui.fold.FoldLayoutPolicy
import com.phoneuse.ui.theme.Buddy
import com.phoneuse.ui.theme.BuddyMood
import com.phoneuse.ui.theme.IconBtn
import com.phoneuse.ui.theme.PuIcons
import com.phoneuse.ui.theme.RoundBtn
import com.phoneuse.ui.theme.floating
import com.phoneuse.ui.theme.StageLight
import com.phoneuse.ui.theme.pu
import com.phoneuse.ui.theme.secretary
import com.phoneuse.ui.theme.stageTint
import com.phoneuse.voice.VoiceState
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** Where the chat pane sits in the fold layouts (FoldLayoutPolicy). */
enum class ChatPaneLayout {
    NORMAL,

    /** A small window beside the app being operated (board UnfoldedSplit): progress header and the current request only. */
    PROGRESS,
}

/**
 * The chat screen: top bar, Today, the timeline or one focused topic,
 * a question card when the agent asks, and the composer. Lays itself out above the keyboard.
 * The composer draft ([input]) is owned by the caller so it survives moving between layouts (fold/unfold).
 */
@Composable
fun ChatScreen(
    vm: ChatViewModel,
    onNewChat: () -> Unit,
    current: Long?,
    attach: AttachActions,
    model: String,
    fast: Boolean,
    showMenuButton: Boolean,
    onMenu: () -> Unit,
    onModelChip: () -> Unit,
    input: TextFieldValue,
    onInput: (TextFieldValue) -> Unit,
    onAppendSpeech: (String) -> Unit,
    modifier: Modifier = Modifier,
    memoryIds: Set<Long>? = null,
    onForgetMemory: (Long) -> Unit = {},
    memoryTexts: Set<String>? = null,
    onRestoreMemory: (com.phoneuse.chat.ForgottenMemory) -> Unit = {},
    onOpenMemory: () -> Unit = {},
    layout: ChatPaneLayout = ChatPaneLayout.NORMAL,
    /** Floats the assistant over the other apps. */
    onFloat: (() -> Unit)? = null,
    /** Scroll position and attach sheet; held by the caller so they survive layout changes. */
    paneState: ChatPaneState = remember { ChatPaneState() },
    /** What the home screen asks the user to set up first. */
    setup: SetupNeeds = SetupNeeds(),
    onSetupAccount: () -> Unit = {},
    onSetupAccessibility: () -> Unit = {},
    /** Settings "Gemini Live (실험)": only then does the ⋯ menu offer Gemini Live. */
    geminiLive: Boolean = false,
) {
    // A tab bar below has already consumed its own height.
    val bottomInsets = WindowInsets.ime.union(WindowInsets.navigationBars).only(WindowInsetsSides.Bottom)
    val c = pu
    val topic by vm.messages.collectAsState()
    val timeline by vm.timeline.collectAsState()
    val view by vm.view.collectAsState()
    val detail = view == ChatView.TOPIC
    val progress = layout == ChatPaneLayout.PROGRESS
    val unified = !progress && !detail
    val messages = if (unified) timeline.messages else topic.takeIf { it.lastOrNull()?.conversationId == current }.orEmpty()
    val conversations by vm.conversations.collectAsState()
    val titles = remember(conversations) { conversations.associate { it.id to it.title } }
    val topicLive by vm.live.collectAsState()
    val live = topicLive && messages.lastOrNull()?.conversationId == current && messages.lastOrNull()?.id == topic.lastOrNull()?.id
    val running by vm.running.collectAsState()
    val runningHere by vm.runningHere.collectAsState()
    val active by vm.activeConversation.collectAsState()
    val streaming by vm.streamingText.collectAsState()
    val liveSteps by vm.liveSteps.collectAsState()
    val liveWebSearch by vm.liveWebSearch.collectAsState()
    // Only the card of the run shown here; another chat's question shows as the banner below.
    val card by vm.cardHere.collectAsState()
    val anyCard by vm.card.collectAsState()
    val pending by vm.pending.collectAsState()

    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val store = remember { AttachmentStore(context) }
    var attachOpen by paneState::attachOpen
    val focus = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    val latestInput by rememberUpdatedState(input)
    var focusRequest by remember { mutableIntStateOf(0) }
    LaunchedEffect(focusRequest) {
        if (focusRequest > 0) runCatching { focus.requestFocus() }
    }

    var visits by remember { mutableIntStateOf(0) }
    LifecycleStartEffect(paneState) {
        val now = System.currentTimeMillis()
        if (HomeRest.rested(paneState.openedAt, now)) paneState.browse = false
        paneState.openedAt = now
        visits++
        onStopOrDispose { }
    }
    // An old talk rests behind the assistant until the user asks for it or says something new.
    val rested = unified && !paneState.browse && !running && anyCard == null && paneState.reveal == null &&
        HomeRest.rested(messages.lastOrNull()?.createdAt, paneState.openedAt)
    val home = rested || (current == null && messages.isEmpty())
    val listState = paneState.listState(if (unified) null else current)
    // Newest content is item 0 of the reversed list. The list keeps its position by item key, so a new
    // message would land below the screen: follow new messages and the start/end of a live answer.
    // Only for a change: a layout change keeps the position the user scrolled to.
    val followKey = Triple(if (unified) null else current, messages.lastOrNull()?.id, live)
    val reveal = paneState.reveal
    LaunchedEffect(followKey, reveal) {
        if (paneState.follow.shouldFollow(followKey) && !home) listState.animateScrollToItem(0)
        // Opened from a result notification or a routine: once that topic's messages are here, its newest one is
        // shown from its start, in place in the one timeline.
        if (reveal != null && reveal == current && !live && messages.isNotEmpty()) {
            val index = messageRows(messages, live = false).indexOfFirst { it.message?.conversationId == reveal }
            val newest = messages.lastOrNull()
            // The newest answer may not be stored yet: wait for it while that topic is the newest.
            val waiting = index == 0 && newest?.role != MessageRole.ASSISTANT
            if (!waiting) {
                paneState.reveal = null
                if (index >= 0) {
                    if (index > 0) listState.scrollToItem(index)
                    withFrameNanos { }
                    revealStart(listState, index)
                }
            }
        }
    }

    fun submit() {
        val t = input.text
        if (t.isBlank() && pending.isEmpty()) return
        when {
            vm.send(t) -> {
                onInput(TextFieldValue(""))
                attachOpen = false
                // The answer gets the room, also when coming back from a task in another app. A keyboard still
                // composing a Korean syllable writes its text back as the focus goes, so that is emptied again.
                scope.launch {
                    repeat(2) { withFrameNanos {} }
                    focusManager.clearFocus()
                    repeat(3) { withFrameNanos {} }
                    if (latestInput.text == t) onInput(TextFieldValue(""))
                }
            }
            pending.isNotEmpty() && (running || card != null) ->
                Toast.makeText(context, tr("You can send photos and files when the current task finishes", "사진과 파일은 지금 작업이 끝나면 보낼 수 있어요"), Toast.LENGTH_SHORT).show()
            runningHere -> Toast.makeText(context, tr("Your instruction is still here. Try Send again when the task finishes.", "지시가 입력창에 남아 있어요. 작업이 끝나면 다시 보내 주세요."), Toast.LENGTH_SHORT).show()
            running -> Toast.makeText(context, tr("You can send when the current task finishes", "지금 작업이 끝나면 보낼 수 있어요"), Toast.LENGTH_SHORT).show()
        }
    }

    var hearing by remember { mutableStateOf<VoiceState?>(null) }
    val configuration = LocalConfiguration.current
    val keyboard = WindowInsets.ime
    val density = LocalDensity.current
    val typing by remember(density) { derivedStateOf { keyboard.getBottom(density) > 0 } }
    var faces by remember { mutableStateOf(false) }
    if (faces) SecretarySheet { faces = false }
    val mood = if (hearing != null) BuddyMood.LISTENING else agentMood(asking = card != null, running = runningHere, acting = liveSteps.isNotEmpty())
    Box(modifier.fillMaxSize().background(c.bg)) {
        if (!progress) HomeLight(home)
        Column(Modifier.fillMaxSize()) {
            if (progress) {
                Box(Modifier.windowInsetsPadding(TopInsets)) { ProgressHeader(mood, onStop = { vm.stop() }) }
            }
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                val inset = if (progress) 0.dp else TopInsets.asPaddingValues().calculateTopPadding()
                // The agent stands in the middle of an empty chat and moves up to the bar once there is one. Its place
                // comes from the height without the keyboard, so nothing moves while the user writes.
                val fontScale = LocalDensity.current.fontScale
                // The ones known from last time first: a row that comes in later pushes the face up.
                val devices by produceState(remember { DeviceNames.last(context) }, visits) {
                    val now = AppGraph.computerTools.computers()
                    if (now != value) DeviceNames.keep(context, now)
                    value = now
                }
                val resting = remember(maxWidth, configuration.screenHeightDp) { arrayOfNulls<Dp>(1) }
                if (!typing) resting[0] = maxHeight
                val face = HomeLayout.place(maxWidth, resting[0] ?: (configuration.screenHeightDp.dp * 0.76f), inset, fontScale, devices.isNotEmpty() || setup.any)
                val stands = home && face != null
                val large = (face?.size ?: 72.dp)
                val largeTop = (face?.top ?: (inset + 64.dp))
                val homeScroll = rememberScrollState()
                if (home) {
                    val below = face?.bottom ?: (inset + BAR_HEIGHT)
                    // Words that the composer would cut in half step back while the user writes.
                    val words by animateFloatAsState(if (!typing || maxHeight >= below + HomeLayout.words(fontScale)) 1f else 0f, tween(140), label = "homeWords")
                    HomeContent(
                        setup, onSetupAccount, onSetupAccessibility, mood,
                        onDevice = { name ->
                            val text = com.phoneuse.i18n.cn("让$name")
                            onInput(TextFieldValue(text, androidx.compose.ui.text.TextRange(text.length)))
                            focusRequest++
                        },
                        below = below,
                        devices = devices,
                        scroll = homeScroll,
                        modifier = Modifier.fillMaxSize().graphicsLayer { alpha = words },
                    )
                } else {
                    MessageList(
                        if (progress) FoldLayoutPolicy.latestExchange(messages) else messages,
                        live, streaming, liveSteps, listState, Modifier.fillMaxSize(),
                        current = current,
                        titles = titles,
                        onContinue = null,
                        onOlder = if (unified && timeline.hasOlder) vm::loadOlder else null,
                        liveWebSearch = liveWebSearch,
                        memoryIds = memoryIds,
                        onForgetMemory = onForgetMemory,
                        memoryTexts = memoryTexts,
                        onRestoreMemory = onRestoreMemory,
                        onOpenMemory = onOpenMemory,
                        // A card button that needs the agent sends its text as the next message of the card's topic.
                        onCardPrompt = { owner, text ->
                            if (!vm.sendCardPrompt(text, owner)) Toast.makeText(context, tr("You can do that when the current task finishes", "지금 작업이 끝나면 할 수 있어요"), Toast.LENGTH_SHORT).show()
                        },
                        topPadding = if (progress) 12.dp else inset + BAR_HEIGHT + 20.dp,
                    )
                }
                if (!progress) {
                    // Messages fade out under the bar, which has the colour of the light there.
                    val barTint = stageTint().copy(alpha = 0.4f).compositeOver(c.bg)
                    Box(
                        Modifier.fillMaxWidth().height(inset + BAR_HEIGHT + 18.dp).graphicsLayer { alpha = if (home) 0f else 1f }
                            .background(Brush.verticalGradient(0f to barTint, 0.84f to barTint, 1f to barTint.copy(alpha = 0f))),
                    )
                    AgentPresence(
                        stands, mood, large, largeTop, inset, level = hearing?.level ?: 0f, onFace = { faces = true },
                        typing = typing, shown = if (typing && face != null) HomeLayout.shown(face, maxHeight) else 1f, scrolled = { homeScroll.value },
                    )
                    TopBar(home && (face != null), mood, model, fast, showMenuButton, onMenu, onModelChip, onNewChat, geminiLive, Modifier.padding(top = inset), onFace = { faces = true },
                        onHistory = if (rested) ({ paneState.browse = true }) else null, onHome = if (!home && unified && paneState.browse && !running) ({ paneState.browse = false }) else null)
                }
            }

            Column(
                Modifier
                    .fillMaxWidth()
                    .windowInsetsPadding(bottomInsets)
                    .padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                AnimatedVisibility(
                    visible = card != null,
                    enter = fadeIn(tween(180)) + slideInVertically(spring(dampingRatio = 0.8f, stiffness = 380f)) { it / 3 },
                    exit = fadeOut(tween(120)) + slideOutVertically { it / 4 },
                ) {
                    // Keep showing the last card while it animates out.
                    var shown by remember { mutableStateOf<ChatCard?>(null) }
                    card?.let { shown = it }
                    shown?.let { ChatCardView(it, onAnswer = { id, text -> vm.answer(id, text) }) }
                }
                if (pending.isNotEmpty() || attach.busy()) {
                    PendingAttachments(
                        pending,
                        busy = attach.busy(),
                        onRemove = { a ->
                            vm.detach(a)
                            scope.launch { store.discard(listOf(a)) }
                        },
                    )
                }
                if (attachOpen) AttachSheet(attach, onDismiss = { attachOpen = false })
                Composer(
                    value = input,
                    onValueChange = onInput,
                    onAppendSpeech = onAppendSpeech,
                    placeholder = when {
                        card is ChatCard.Confirm -> tr("Say here if you want it different", "다르게 하려면 여기에 말해요")
                        card is ChatCard.Ask -> tr("You can type another answer", "다른 답을 써도 돼요")
                        progress && runningHere -> tr("Instruct differently", "다르게 지시")
                        runningHere -> tr("You can instruct while I work", "작업 중에도 지시할 수 있어요")
                        pending.any { it.kind == com.phoneuse.chat.AttachmentKind.IMAGE } -> tr("Ask with the photo", "사진과 함께 물어보기")
                        pending.isNotEmpty() -> tr("Ask with the file", "파일과 함께 물어보기")
                        home -> tr("Ask me anything", "무엇이든 말해 주세요")
                        else -> tr("Message or task", "메시지 또는 할 일")
                    },
                    // Stop and steering belong to the run shown here; another conversation's run has the banner.
                    running = runningHere,
                    showMic = card !is ChatCard.Confirm,
                    onSend = { submit() },
                    onStop = { vm.stop() },
                    focusRequester = focus,
                    attachOpen = attachOpen,
                    onAttach = { attachOpen = !attachOpen },
                    hasAttachments = pending.isNotEmpty(),
                    onHearing = { hearing = it },
                    onFloat = onFloat?.takeIf { !runningHere && card == null },
                )
            }
        }
    }
}

/** Height of the floating top bar, under the status bar. */
private val BAR_HEIGHT = 60.dp

private val SMALL_AGENT = 36.dp

private val TopInsets: WindowInsets
    @Composable get() = WindowInsets.statusBars.union(WindowInsets.displayCutout).only(WindowInsetsSides.Top)

/** The face for what the run here is doing; a run that just ended leaves a smile for a moment. */
@Composable
private fun agentMood(asking: Boolean, running: Boolean, acting: Boolean): BuddyMood {
    var smiling by remember { mutableStateOf(false) }
    var wasRunning by remember { mutableStateOf(running) }
    LaunchedEffect(running) {
        if (wasRunning && !running) {
            smiling = true
            wasRunning = false
            delay(2_400)
            smiling = false
        }
        wasRunning = running
    }
    return when {
        asking -> BuddyMood.ASKING
        running && acting -> BuddyMood.WORKING
        running -> BuddyMood.THINKING
        smiling -> BuddyMood.HAPPY
        else -> BuddyMood.IDLE
    }
}

/** The secretary's own light behind the chat: full while it is empty, only a trace once there is a conversation. */
@Composable
private fun HomeLight(home: Boolean) {
    val shown by animateFloatAsState(if (home) 1f else 0.4f, tween(420), label = "homeLight")
    StageLight(secretary(), strength = { shown })
}

/** 点头像换人。不裁成圆、不加水波纹：正在听时的光环画在头像外面，裁了就没了。 */
@Composable
private fun Modifier.faceButton(enabled: Boolean, onClick: () -> Unit): Modifier =
    clickable(remember { MutableInteractionSource() }, null, enabled, tr("Change portrait", "얼굴 바꾸기"), Role.Button, onClick)

/** The agent itself: large in an empty chat, small at the top of a conversation, moving between the two. */
@Composable
private fun AgentPresence(
    home: Boolean, mood: BuddyMood, large: Dp, largeTop: Dp, inset: Dp, level: Float, onFace: () -> Unit,
    typing: Boolean, shown: Float, scrolled: () -> Int,
) {
    val p by animateFloatAsState(if (home) 0f else 1f, spring(dampingRatio = 0.78f, stiffness = 170f), label = "agentPlace")
    val size = large + (SMALL_AGENT - large) * p
    val top = largeTop + (inset + 4.dp - largeTop) * p
    if (p >= 0.99f) return
    // Hands over to the small face in the bar as it arrives there.
    // Laid out free of the pane's height: the keyboard takes room from the pane, and the face must not be squeezed by it.
    // It shrinks as a picture: the same face all the way, not swapped for the flat one as it sets off.
    Box(
        Modifier.fillMaxWidth().wrapContentHeight(Alignment.Top, unbounded = true)
            .offset { IntOffset(0, top.coerceAtLeast(0.dp).roundToPx() - if (home) scrolled() else 0) }
            .graphicsLayer {
                alpha = (1f - p).coerceIn(0f, 1f) * shown
                scaleX = (size / large).coerceAtLeast(0.1f)
                scaleY = scaleX
                transformOrigin = TransformOrigin(0.5f, 0f)
            },
        contentAlignment = Alignment.TopCenter,
    ) {
        Buddy(
            large, mood = mood, level = level, live = true,
            modifier = Modifier.faceButton(home && shown > 0.5f, onFace),
        )
        // 压在头像下沿，不另占一行：外屏矮，多一行就会把下面的设备卡片挤到输入框后面。
        if (home && p < 0.01f && !typing) ChangeFaceChip(onFace, Modifier.padding(top = large - 20.dp))
    }
}

@Composable
private fun TopBar(
    home: Boolean,
    mood: BuddyMood,
    model: String,
    fast: Boolean,
    showMenuButton: Boolean,
    onMenu: () -> Unit,
    onModelChip: () -> Unit,
    onNewChat: () -> Unit,
    geminiLive: Boolean,
    modifier: Modifier = Modifier,
    /** The small face was tapped. */
    onFace: () -> Unit = {},
    /** Shows the earlier messages behind the resting agent. */
    onHistory: (() -> Unit)? = null,
    /** Back from them to the agent. */
    onHome: (() -> Unit)? = null,
) {
    val c = pu
    var menu by remember { mutableStateOf(false) }
    var live by remember { mutableStateOf(false) }
    // A flat bar: past conversations, the agent and its model in the middle, the rest behind "⋯".
    Box(modifier.fillMaxWidth().height(BAR_HEIGHT).padding(horizontal = 8.dp)) {
        when {
            showMenuButton -> IconBtn(PuIcons.History, tr("Conversations", "대화 목록"), onMenu, Modifier.align(Alignment.CenterStart))
            onHistory != null -> RoundBtn(PuIcons.History, tr("Earlier messages", "이전 대화", "之前的对话"), onHistory, Modifier.align(Alignment.CenterStart).padding(start = 8.dp))
            onHome != null -> RoundBtn(PuIcons.Back, tr("Back", "뒤로"), onHome, Modifier.align(Alignment.CenterStart).padding(start = 8.dp))
        }
        // While the chat is empty the large agent stands below with the model under it.
        val drop by animateDpAsState(if (home) 4.dp else 0.dp, spring(dampingRatio = 0.8f, stiffness = 260f), label = "modelDrop")
        val face by animateFloatAsState(if (home) 0f else 1f, tween(220), label = "barFace")
        Row(
            Modifier
                .align(Alignment.Center)
                .padding(horizontal = 56.dp)
                .offset(y = drop)
                .heightIn(min = 44.dp)
                .clip(RoundedCornerShape(22.dp))
                .clickable(role = Role.Button, onClick = onModelChip)
                .semantics {
                    contentDescription = if (model.isBlank()) tr("No AI connected. Connect one", "연결된 AI 없음. 연결하기")
                    else tr("Model: ${modelDisplayName(model)}${if (fast) ", $FAST_MODE_LABEL" else ""}. Change", "모델: ${modelDisplayName(model)}${if (fast) ", $FAST_MODE_LABEL" else ""}. 바꾸기", "模型：${modelDisplayName(model)}${if (fast) ", $FAST_MODE_LABEL" else ""}。更换")
                }
                .padding(horizontal = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp),
        ) {
            if (face > 0f) Box(
                Modifier.graphicsLayer { alpha = face }.faceButton(!home, onFace),
            ) { Buddy(36.dp, mood = mood) }
            Column(Modifier.weight(1f, fill = false)) {
                if (!home) Text(secretary().label, fontSize = 16.sp, lineHeight = 20.sp, fontWeight = FontWeight.Bold, color = c.text, maxLines = 1)
                Text(
                    // Blank: nothing is connected yet, and the sheet it opens is the connect flow.
                    if (model.isBlank()) tr("Connect an AI", "AI 연결하기") else modelChipName(model),
                    fontSize = if (home) 14.sp else 12.sp,
                    lineHeight = if (home) 19.sp else 16.sp,
                    fontWeight = FontWeight.Medium,
                    color = c.textSub,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Icon(PuIcons.ChevronDown, null, tint = c.textSub, modifier = Modifier.size(14.dp))
        }
        // The menu holds only the experimental Gemini Live, so it is there only when that is turned on.
        if (geminiLive) Box(Modifier.align(Alignment.CenterEnd)) {
            IconBtn(PuIcons.More, tr("More", "더 보기"), { menu = true })
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }, containerColor = c.surface, shape = RoundedCornerShape(20.dp)) {
                // An empty chat is already new.
                DropdownMenuItem(
                    text = { Text("Gemini Live", color = c.text) },
                    leadingIcon = { Icon(PuIcons.Mic, null, tint = c.text, modifier = Modifier.size(20.dp)) },
                    onClick = { menu = false; live = true },
                )
            }
        }
    }
    if (live && geminiLive) com.phoneuse.live.LiveDialog { live = false }
}

/** In a small window beside the app being operated: who is working and the way to stop it, in place of the top bar. */
@Composable
private fun ProgressHeader(mood: BuddyMood, onStop: () -> Unit) {
    val c = pu
    Row(
        Modifier.fillMaxWidth().padding(start = 16.dp, end = 12.dp, top = 8.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Buddy(36.dp, mood = mood)
        Text(
            tr("Operating another app", "다른 앱 조작 중"), Modifier.weight(1f).padding(horizontal = 10.dp),
            fontSize = 16.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold, color = c.text, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
        StopPill(onStop)
    }
}

/** Stop, spelled out: wherever a run can be ended without looking for it. */
@Composable
fun StopPill(onStop: () -> Unit, modifier: Modifier = Modifier) {
    val c = pu
    Row(
        modifier
            .heightIn(min = 48.dp)
            .clip(RoundedCornerShape(24.dp))
            .background(c.dangerSoft)
            .clickable(role = Role.Button, onClickLabel = tr("Stop task", "작업 중단"), onClick = onStop)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        Box(Modifier.size(11.dp).clip(RoundedCornerShape(3.dp)).background(c.danger))
        Text(tr("Stop", "중단"), fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.SemiBold, color = c.danger)
    }
}

/**
 * Scrolls the reversed message list so item [index] (0 = the newest) shows from its top: an answer taller than the
 * list would otherwise show only its end. A short one is left where it is.
 */
private suspend fun revealStart(state: LazyListState, index: Int) {
    val info = state.layoutInfo
    val item = info.visibleItemsInfo.firstOrNull { it.index == index } ?: return
    val viewport = info.viewportSize.height - info.beforeContentPadding - info.afterContentPadding
    if (viewport <= 0 || item.size <= viewport) return
    state.scrollToItem(index, item.size - viewport)
}
