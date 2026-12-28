package com.phoneuse.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.sp
import com.phoneuse.app.ThemeMode

/** Design tokens for the light and dark themes. */
@Immutable
data class PuColors(
    val dark: Boolean,
    val bg: Color,
    val surface: Color,
    val line: Color,
    val lineSoft: Color,
    val inputBorder: Color,
    val text: Color,
    val textSub: Color,
    /** Secondary body text (step lines, card bodies). */
    val text2: Color,
    val bubble: Color,
    /** The user's own words in the conversation. */
    val userBubble: Color,
    val onUserBubble: Color,
    /** What the agent says, on [bg]. */
    val agentBubble: Color,
    /** Fill of primary buttons, send/stop and switches. */
    val primary: Color,
    val onPrimary: Color,
    /**
     * Highlights (selected states, links, the agent's orb): 米洛的翡翠色，和电脑版 Theme.swift 用同一组颜色。
     */
    val accent: Color,
    val onAccent: Color,
    val accentText: Color,
    val accentSoft: Color,
    val accentBorder: Color,
    val danger: Color,
    val dangerSoft: Color,
    val dangerBorder: Color,
    val money: Color,
    val moneySoft: Color,
    val moneyBorder: Color,
    val secure: Color,
    val secureSoft: Color,
    val secureBorder: Color,
    val success: Color,
    val successSoft: Color,
    /** Sunken boxes inside cards (file lists, quoted content). */
    val sunken: Color,
    val chip: Color,
    val segmentBg: Color,
    val segmentOn: Color,
    val switchOff: Color,
    val radioOff: Color,
    val scrim: Color,
    val glow: Color,
    val agentDot: Color,
    val liveBg: Color,
    val liveBorder: Color,
    val liveText: Color,
    /** Memory: used-memory chips, the "기억했어요" line. */
    val memory: Color,
    val memorySoft: Color,
    val memoryText: Color,
    /** Background of a memory the app is not sure about ("맞나요?"). */
    val guessBg: Color,
)

val LightPu = PuColors(
    dark = false,
    bg = Color(0xFFF3F7F5),
    surface = Color(0xFFFFFFFF),
    line = Color(0xFFDFE7E3),
    lineSoft = Color(0xFFEBF0EE),
    inputBorder = Color(0xFFCFD9D4),
    text = Color(0xFF101C19),
    textSub = Color(0xFF51605B),
    text2 = Color(0xFF2C3A36),
    bubble = Color(0xFFFFFFFF),
    userBubble = Color(0xFF0B7A5E),
    onUserBubble = Color(0xFFFFFFFF),
    agentBubble = Color(0xFFFFFFFF),
    primary = Color(0xFF0B7A5E),
    onPrimary = Color(0xFFFFFFFF),
    accent = Color(0xFF0B7A5E),
    onAccent = Color(0xFFFFFFFF),
    accentText = Color(0xFF075A45),
    accentSoft = Color(0xFFE1F1EB),
    accentBorder = Color(0xFFBADFD1),
    danger = Color(0xFFD33F35),
    dangerSoft = Color(0xFFFCEBEA),
    dangerBorder = Color(0xFFF4CCC9),
    money = Color(0xFF0B7350),
    moneySoft = Color(0xFFE2F4EC),
    moneyBorder = Color(0xFFBFE4D3),
    secure = Color(0xFF0B7A5E),
    secureSoft = Color(0xFFE1F1EB),
    secureBorder = Color(0xFFBADFD1),
    success = Color(0xFF0B8457),
    successSoft = Color(0xFFE2F4EC),
    sunken = Color(0xFFEFF4F2),
    chip = Color(0xFFE9F0ED),
    segmentBg = Color(0xFFE6EDEA),
    segmentOn = Color(0xFFFFFFFF),
    switchOff = Color(0xFFC6D0CB),
    radioOff = Color(0xFF98A49F),
    scrim = Color(0x5C0B0E14),
    glow = Color(0xFF1FA47E),
    agentDot = Color(0xFF0B7A5E),
    liveBg = Color(0xFFE1F1EB),
    liveBorder = Color(0xFFBADFD1),
    liveText = Color(0xFF101C19),
    memory = Color(0xFFA34617),
    memorySoft = Color(0xFFFFF1E7),
    memoryText = Color(0xFF4A3428),
    guessBg = Color(0xFFFFF6E3),
)

val DarkPu = PuColors(
    dark = true,
    bg = Color(0xFF0C1010),
    surface = Color(0xFF1A1F1F),
    line = Color(0xFF2B3232),
    lineSoft = Color(0xFF222828),
    inputBorder = Color(0xFF384140),
    text = Color(0xFFF1F6F4),
    textSub = Color(0xFFAAB7B2),
    text2 = Color(0xFFD5DEDA),
    bubble = Color(0xFF1A1F1F),
    userBubble = Color(0xFF0A6A52),
    onUserBubble = Color(0xFFFFFFFF),
    agentBubble = Color(0xFF1A1F1F),
    primary = Color(0xFF4FD1A8),
    onPrimary = Color(0xFF04211A),
    accent = Color(0xFF4FD1A8),
    onAccent = Color(0xFF04211A),
    accentText = Color(0xFF8CE8CB),
    accentSoft = Color(0xFF16302A),
    accentBorder = Color(0xFF24503F),
    danger = Color(0xFFFF7F73),
    dangerSoft = Color(0xFF3A1D1C),
    dangerBorder = Color(0xFF5E2C2A),
    money = Color(0xFF5FD3A5),
    moneySoft = Color(0xFF12312A),
    moneyBorder = Color(0xFF1F4F42),
    secure = Color(0xFF4FD1A8),
    secureSoft = Color(0xFF16302A),
    secureBorder = Color(0xFF24503F),
    success = Color(0xFF4FD1A0),
    successSoft = Color(0xFF12312A),
    sunken = Color(0xFF121717),
    chip = Color(0xFF242B2A),
    segmentBg = Color(0xFF1A1F1F),
    segmentOn = Color(0xFF38413F),
    switchOff = Color(0xFF3A4342),
    radioOff = Color(0xFF66716E),
    scrim = Color(0x99000000),
    glow = Color(0xFF4FD1A8),
    agentDot = Color(0xFF4FD1A8),
    liveBg = Color(0xFF16302A),
    liveBorder = Color(0xFF24503F),
    liveText = Color(0xFFF1F6F4),
    memory = Color(0xFFFFB58A),
    memorySoft = Color(0xFF33241B),
    memoryText = Color(0xFFF3DDD0),
    guessBg = Color(0xFF2E2717),
)

val LocalPu = staticCompositionLocalOf { LightPu }

/** Shorthand for the current palette. */
val pu: PuColors
    @Composable get() = LocalPu.current

/** The phone's own sans-serif: it has the Hangul and Arabic of the device and shows at once, offline too. */
val PuSans: FontFamily = FontFamily.SansSerif

/** Code, file paths and sign-in codes. */
val PuMono: FontFamily = FontFamily.Monospace

/** Times, distances and counts: the text face with figures of one width. */
val MonoStyle = TextStyle(fontFamily = PuSans, fontFeatureSettings = "tnum")

private val BaseText = TextStyle(fontFamily = PuSans, fontSize = 15.sp, lineHeight = 23.sp, letterSpacing = (-0.1).sp)

private val PuTypography = Typography().let { t ->
    Typography(
        displayLarge = t.displayLarge.copy(fontFamily = PuSans),
        displayMedium = t.displayMedium.copy(fontFamily = PuSans),
        displaySmall = t.displaySmall.copy(fontFamily = PuSans),
        headlineLarge = t.headlineLarge.copy(fontFamily = PuSans),
        headlineMedium = t.headlineMedium.copy(fontFamily = PuSans),
        headlineSmall = t.headlineSmall.copy(fontFamily = PuSans),
        titleLarge = t.titleLarge.copy(fontFamily = PuSans),
        titleMedium = t.titleMedium.copy(fontFamily = PuSans),
        titleSmall = t.titleSmall.copy(fontFamily = PuSans),
        bodyLarge = BaseText,
        bodyMedium = BaseText,
        bodySmall = t.bodySmall.copy(fontFamily = PuSans),
        labelLarge = t.labelLarge.copy(fontFamily = PuSans),
        labelMedium = t.labelMedium.copy(fontFamily = PuSans),
        labelSmall = t.labelSmall.copy(fontFamily = PuSans),
    )
}

@Composable
fun isDark(mode: ThemeMode): Boolean = when (mode) {
    ThemeMode.SYSTEM -> isSystemInDarkTheme()
    ThemeMode.LIGHT -> false
    ThemeMode.DARK -> true
}

/** [fontScale]: Settings "글자 크기", on top of the system font size. */
@Composable
fun PhoneUseTheme(dark: Boolean, fontScale: Float = 1f, content: @Composable () -> Unit) {
    val c = if (dark) DarkPu else LightPu
    val scheme = if (dark) {
        darkColorScheme(
            primary = c.primary, onPrimary = c.onPrimary, background = c.bg, onBackground = c.text,
            surface = c.surface, onSurface = c.text, onSurfaceVariant = c.textSub, outline = c.inputBorder,
            outlineVariant = c.line, error = c.danger, surfaceContainerLow = c.surface, surfaceContainer = c.surface,
            surfaceContainerHigh = c.surface, surfaceContainerHighest = c.surface, scrim = Color.Black,
        )
    } else {
        lightColorScheme(
            primary = c.primary, onPrimary = c.onPrimary, background = c.bg, onBackground = c.text,
            surface = c.surface, onSurface = c.text, onSurfaceVariant = c.textSub, outline = c.inputBorder,
            outlineVariant = c.line, error = c.danger, surfaceContainerLow = c.surface, surfaceContainer = c.surface,
            surfaceContainerHigh = c.surface, surfaceContainerHighest = c.surface, scrim = Color.Black,
        )
    }
    val selection = TextSelectionColors(handleColor = c.accent, backgroundColor = c.accent.copy(alpha = 0.22f))
    MaterialTheme(colorScheme = scheme, typography = PuTypography) {
        CompositionLocalProvider(
            LocalPu provides c,
            androidx.compose.foundation.text.selection.LocalTextSelectionColors provides selection,
        ) {
            if (fontScale == 1f) {
                content()
            } else {
                val d = LocalDensity.current
                CompositionLocalProvider(LocalDensity provides Density(d.density, d.fontScale * fontScale), content = content)
            }
        }
    }
}
