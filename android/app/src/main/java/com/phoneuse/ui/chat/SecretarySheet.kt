package com.phoneuse.ui.chat

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.phoneuse.i18n.tr
import com.phoneuse.ui.settings.SecretaryPicker
import com.phoneuse.ui.settings.SheetChrome
import com.phoneuse.ui.theme.PuIcons
import com.phoneuse.ui.theme.SheetGrip
import com.phoneuse.ui.theme.SheetShape
import com.phoneuse.ui.theme.card
import com.phoneuse.ui.theme.pu

/** 换头像的面板：点首页的大头像、它下面的“换头像”，或对话顶上的小头像都会打开。点了谁马上换，面板留着好接着比。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SecretarySheet(onDismiss: () -> Unit) {
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        shape = SheetShape,
        containerColor = pu.surface,
        scrimColor = pu.scrim,
        dragHandle = { SheetGrip() },
    ) {
        SheetChrome(tr("Choose your secretary", "비서 고르기"), null) {
            Column(Modifier.padding(start = 8.dp, end = 8.dp, bottom = 20.dp).navigationBarsPadding()) { SecretaryPicker(large = true) }
        }
    }
}

/** 压在首页大头像下沿的小按钮：看得见的入口，不用猜头像能点。 */
@Composable
fun ChangeFaceChip(onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = pu
    Row(
        modifier.heightIn(min = 36.dp).card(RoundedCornerShape(20.dp)).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(PuIcons.Person, null, tint = c.accentText, modifier = Modifier.size(17.dp))
        Text(tr("Change portrait", "얼굴 바꾸기"), fontSize = 14.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold, color = c.accentText, maxLines = 1)
    }
}
