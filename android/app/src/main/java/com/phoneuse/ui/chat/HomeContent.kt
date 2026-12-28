package com.phoneuse.ui.chat

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.phoneuse.i18n.tr
import com.phoneuse.ui.theme.BuddyMood
import com.phoneuse.ui.theme.IconTile
import com.phoneuse.ui.theme.Panel
import com.phoneuse.ui.theme.PanelDivider
import com.phoneuse.ui.theme.PuIcons
import com.phoneuse.ui.theme.card
import com.phoneuse.ui.theme.pu
import com.phoneuse.ui.theme.secretary
import java.time.LocalTime

/** The greeting by the time of day. */
object HomeText {
    fun greeting(hour: Int, name: String): String = when (hour) {
        in 5..10 -> tr("Good morning, I'm $name", "좋은 아침이에요, ${name}예요", "早上好，我是$name")
        in 11..12 -> tr("Hello, I'm $name", "안녕하세요, ${name}예요", "中午好，我是$name")
        in 13..17 -> tr("Good afternoon, I'm $name", "안녕하세요, ${name}예요", "下午好，我是$name")
        else -> tr("Good evening, I'm $name", "좋은 저녁이에요, ${name}예요", "晚上好，我是$name")
    }
}

/** What still has to be set up before the agent can work; null entries are done. */
data class SetupNeeds(val account: Boolean = false, val accessibility: Boolean = false) {
    val any: Boolean get() = account || accessibility
}

/** A new chat before its first message: the agent (drawn by [AgentPresence]), a greeting, the user's other devices, and what is left to set up. */
@Composable
fun HomeContent(
    setup: SetupNeeds,
    onSetupAccount: () -> Unit,
    onSetupAccessibility: () -> Unit,
    mood: BuddyMood,
    /** A device was tapped: the next message goes to it. */
    onDevice: (String) -> Unit,
    /** Where the agent ends, from the top of this pane. */
    below: Dp,
    /** The user's other devices. */
    devices: List<String>,
    /** The agent above moves with it. */
    scroll: ScrollState,
    modifier: Modifier = Modifier,
) {
    val c = pu
    Column(
        modifier.verticalScroll(scroll).padding(start = 24.dp, end = 24.dp, top = below + HomeLayout.GAP, bottom = 12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            HomeText.greeting(LocalTime.now().hour, secretary().label),
            Modifier.semantics { heading() },
            fontSize = 26.sp, lineHeight = 34.sp, letterSpacing = (-0.4).sp, fontWeight = FontWeight.Bold, color = c.text, textAlign = TextAlign.Center,
        )
        Text(
            if (mood == BuddyMood.LISTENING) tr("I'm listening…", "듣고 있어요…", "在听，您说……") else tr("What should I do for you?", "무엇을 해 드릴까요?"),
            Modifier.padding(top = 6.dp), fontSize = 16.sp, lineHeight = 23.sp, color = c.textSub, textAlign = TextAlign.Center,
        )
        if (devices.isNotEmpty() && !setup.any) {
            Row(Modifier.padding(top = 22.dp).widthIn(max = 460.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                // Three or more in a row have no room beside the icon, so the name goes under it.
                for (name in devices) DeviceChip(name, narrow = devices.size > 2, Modifier.weight(1f)) { onDevice(name) }
            }
        }
        if (setup.any) {
            Spacer(Modifier.height(28.dp))
            Panel(Modifier.widthIn(max = 420.dp)) {
                Text(
                    tr("Before we start", "시작하기 전에"),
                    Modifier.padding(start = 20.dp, end = 20.dp, top = 16.dp, bottom = 4.dp),
                    fontSize = 13.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold, color = pu.textSub,
                )
                if (setup.account) SetupRow(PuIcons.Spark, tr("Connect your AI account", "AI 계정 연결하기"), tr("ChatGPT or an API key", "ChatGPT 또는 API 키"), onSetupAccount)
                if (setup.account && setup.accessibility) PanelDivider(start = 68.dp)
                if (setup.accessibility) SetupRow(PuIcons.Hand, tr("Let me use the screen", "화면 조작 허용하기"), tr("Turn on the accessibility service", "접근성 서비스를 켜 주세요"), onSetupAccessibility)
                Spacer(Modifier.height(6.dp))
            }
        }
    }
}

/** One of the user's other devices: tapping it starts a message for it. */
@Composable
private fun DeviceChip(name: String, narrow: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val c = pu
    val icon = if (com.phoneuse.connectors.ComputerTools.HOME in name) PuIcons.House else if (Regex("台式|desktop|デスクトップ|데스크톱|escritorio|sobremesa|bureau|настольн", RegexOption.IGNORE_CASE).containsMatchIn(name)) PuIcons.Desktop else PuIcons.Laptop
    if (narrow) {
        Column(
            modifier.heightIn(min = HomeLayout.CARD).card(RoundedCornerShape(20.dp))
                .clickable(role = Role.Button, onClickLabel = tr("Give it a task", "할 일 맡기기", "派活"), onClick = onClick).padding(horizontal = 6.dp, vertical = 9.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterVertically),
        ) {
            Icon(icon, null, tint = c.accentText, modifier = Modifier.size(20.dp))
            Text(name, fontSize = 14.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        return
    }
    Row(
        modifier.heightIn(min = HomeLayout.CARD).card(RoundedCornerShape(20.dp))
            .clickable(role = Role.Button, onClickLabel = tr("Give it a task", "할 일 맡기기", "派活"), onClick = onClick).padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconTile(icon, c.accentText, c.accentSoft)
        Column(Modifier.padding(start = 10.dp)) {
            Text(name, fontSize = 15.5.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(tr("Give it a task", "할 일 맡기기", "派活"), fontSize = 12.5.sp, lineHeight = 17.sp, color = c.textSub, maxLines = 1)
        }
    }
}

@Composable
private fun SetupRow(icon: ImageVector, title: String, sub: String, onClick: () -> Unit) {
    val c = pu
    Row(
        Modifier.fillMaxWidth().heightIn(min = 64.dp).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 20.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconTile(icon, c.accentText, c.accentSoft)
        Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
            Text(title, fontSize = 16.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold, color = c.text)
            Text(sub, fontSize = 13.5.sp, lineHeight = 19.sp, color = c.textSub)
        }
        Icon(PuIcons.ChevronRight, null, tint = c.textSub, modifier = Modifier.size(18.dp))
    }
}
