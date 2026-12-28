package com.phoneuse.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.phoneuse.app.AuthMode
import com.phoneuse.app.CompatibleEndpoints
import com.phoneuse.app.Experts
import com.phoneuse.app.SettingsStore
import com.phoneuse.i18n.cn
import com.phoneuse.i18n.tr
import com.phoneuse.ui.collectNow
import com.phoneuse.ui.theme.BodyText
import com.phoneuse.ui.theme.PuDialog
import com.phoneuse.ui.theme.PuIcons
import com.phoneuse.ui.theme.pu
import kotlinx.coroutines.launch

/** “请教更聪明的 AI”：干活的模型想不明白时问谁。[providers] 里连好的都能选，不影响平时用哪个。 */
@Composable
internal fun ExpertSection(settings: SettingsStore, providers: List<ProviderState>?) {
    val scope = rememberCoroutineScope()
    val now by settings.expert.collectNow(Experts.AUTO)
    var choosing by remember { mutableStateOf(false) }
    var server by remember { mutableStateOf(false) }
    val options = buildList {
        add(Experts.AUTO to cn("自动：自己服务器上的专家"))
        providers.orEmpty().filter { it.connected && it.mode != AuthMode.COMPATIBLE }.forEach { add(it.mode.name to providerName(it.mode) + " · " + modelLine(it)) }
        add(Experts.SERVER to cn("另外一台服务器…"))
        add(Experts.OFF to cn("不请教"))
    }
    Section(cn("请教更聪明的 AI"))
    Group {
        NavRow(
            PuIcons.Spark, cn("难题问谁"), options.firstOrNull { it.first == now }?.second?.trimEnd('…') ?: options.first().second,
            onClick = { choosing = true }, sub = cn("遇到想不明白的、好几步的事，先问它再动手"), first = true, anchor = "model.expert",
        )
    }
    if (choosing) ChoiceDialog(
        cn("难题问谁"), options, now, { choosing = false },
        note = cn("只在需要时问。会把你的问题发给它，有时还有当时屏幕上的文字；用外面的 AI 会花那边的额度。ChatGPT、Claude、Gemini 先在上面连好，这里就能选。"),
    ) { v -> if (v == Experts.SERVER) server = true else scope.launch { settings.setExpert(v) } }
    if (server) ExpertServerDialog(settings) { server = false }
}

@Composable
private fun ExpertServerDialog(settings: SettingsStore, onDone: () -> Unit) {
    val scope = rememberCoroutineScope()
    var base by remember { mutableStateOf("") }
    var model by remember { mutableStateOf("") }
    var key by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { settings.expertServer().let { (b, m, k) -> base = b; model = m; key = k } }
    PuDialog(
        cn("另外一台服务器"), onDone, tr("Save", "저장"),
        {
            when (val parsed = CompatibleEndpoints.parse(base)) {
                is CompatibleEndpoints.Parsed.Ok -> if (model.isBlank()) error = cn("还没填模型名") else scope.launch {
                    settings.saveExpertServer(parsed.baseUrl, model.trim(), key.trim())
                    settings.setExpert(Experts.SERVER)
                    onDone()
                }
                else -> error = cn("地址要以 https:// 开头，例如 https://api.deepseek.com/v1")
            }
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            BodyText(cn("OpenAI 格式的都行：DeepSeek、Kimi、GLM、OpenRouter，或者你自己的。"))
            FieldBox(base, { base = it; error = null }, "https://…/v1", tr("Server address", "서버 주소"), fill = pu.bg)
            FieldBox(model, { model = it; error = null }, "deepseek-reasoner", cn("模型名"), fill = pu.bg)
            FieldBox(key, { key = it }, tr("API key", "API 키"), tr("API key", "API 키"), secret = true, fill = pu.bg)
            error?.let { BodyText(it, color = pu.danger) }
            Spacer(Modifier.size(2.dp))
        }
    }
}
