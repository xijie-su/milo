package com.phoneuse.i18n

import android.os.LocaleList
import java.util.Locale

/**
 * The app's language: that of the device when it is one of [CODES], else English.
 *
 * User-facing text is written in place as [tr]("English", "한국어"), so both stay next to each other and plain JVM code
 * (routines, nudges, cards) can be localized without a Context. The other languages are looked up by the English text: Arabic
 * in [ArabicStrings], Chinese in [ChineseStrings], the rest in a [Phrasebook]. Text with no entry stays English. Unit tests run
 * in Korean (`user.language=ko` in app/build.gradle.kts), so existing assertions keep their Korean text.
 */
object Lang {
    val CODES = setOf("en", "ko", "zh", "ar") + Phrasebook.FROM_FILE

    @Volatile
    var korean: Boolean = isKorean(Locale.getDefault())

    @Volatile
    var arabic: Boolean = isArabic(Locale.getDefault())

    /** 简体中文（设备语言为中文时）。 */
    @Volatile
    var chinese: Boolean = isChinese(Locale.getDefault())

    /** One of [Phrasebook.FROM_FILE], or null when the app runs in English, Korean, Arabic or Chinese. */
    @Volatile
    var other: String? = otherOf(Locale.getDefault())

    /** Follows [locales]' first language; called at startup and when the configuration changes. */
    fun update(locales: LocaleList) = follow(locales.takeIf { !it.isEmpty }?.get(0) ?: Locale.getDefault())

    fun follow(locale: Locale) {
        korean = isKorean(locale)
        arabic = isArabic(locale)
        chinese = isChinese(locale)
        other = otherOf(locale)
    }

    fun isKorean(locale: Locale): Boolean = locale.language == "ko"

    fun isArabic(locale: Locale): Boolean = locale.language == "ar"

    fun isChinese(locale: Locale): Boolean = locale.language == "zh"

    private fun otherOf(locale: Locale) = locale.language.takeIf { it in Phrasebook.FROM_FILE }

    /** 助理的名字，各种语言里怎么写。 */
    val milo: String get() = if (chinese) "米洛" else if (korean) "밀로" else "Milo"

    /** The language's two letters. */
    val code: String get() = if (korean) "ko" else if (arabic) "ar" else if (chinese) "zh" else other ?: "en"

    /** For the names of days and months. */
    val locale: Locale get() = if (chinese) Locale.SIMPLIFIED_CHINESE else Locale.forLanguageTag(code)

    /** The language's English name, for instructions to the model. */
    val name: String get() = if (chinese) "Simplified Chinese" else locale.getDisplayLanguage(Locale.ENGLISH)

    /** The language tag the model is told to answer in when the user's own words do not settle it. */
    val tag: String get() = if (chinese) "zh-CN" else code

    /** With a country, which speech services want. */
    val speechTag: String get() = SPEECH.getValue(code)

    private val SPEECH = mapOf(
        "en" to "en-US", "ko" to "ko-KR", "zh" to "zh-CN", "ar" to "ar-SA", "ja" to "ja-JP", "es" to "es-ES", "fr" to "fr-FR", "de" to "de-DE", "ru" to "ru-RU",
    )
}

/** [en], or [ko] when the app runs in Korean, or the words of the app's language for [en] (English if it has none). */
fun tr(en: String, ko: String, zh: String? = null): String = when {
    Lang.korean -> ko
    Lang.arabic -> ArabicStrings.translate(en)
    Lang.chinese -> zh ?: ChineseStrings.translate(en)
    else -> Lang.other?.let { Phrasebook.of(it).find(en) } ?: en
}

/** Text whose original is Chinese (the voice assistant): [zh] itself in Chinese, else looked up in the app's language, then in English. */
fun cn(zh: String): String =
    if (Lang.chinese) zh else Phrasebook.of(Lang.code).find(zh) ?: Phrasebook.of("en").find(zh) ?: zh
