package com.phoneuse.ui.chat

import com.phoneuse.i18n.tr
import com.phoneuse.chat.Conversation
import com.phoneuse.i18n.Lang
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

private val WEEKDAYS_KO = arrayOf("월", "화", "수", "목", "금", "토", "일")
private val WEEKDAYS_EN = arrayOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
private val WEEKDAYS_ZH = arrayOf("周一", "周二", "周三", "周四", "周五", "周六", "周日")
private fun weekday(d: java.time.DayOfWeek) = when {
    Lang.korean -> WEEKDAYS_KO[d.value - 1]
    Lang.chinese -> WEEKDAYS_ZH[d.value - 1]
    Lang.other != null -> d.getDisplayName(java.time.format.TextStyle.SHORT, Lang.locale)
    else -> WEEKDAYS_EN[d.value - 1]
}

private val MONTH_DAY_EN = DateTimeFormatter.ofPattern("MMM d", Locale.ENGLISH)

/** "gpt-6.1-terra" → "GPT-6.1 Terra"; ids that are not `gpt-<version>-…` are shown as they are. */
fun modelDisplayName(id: String): String {
    // No model yet: an OpenAI-compatible server before one is picked.
    if (id.isBlank()) return com.phoneuse.i18n.tr("Choose a model", "모델 선택")
    val parts = id.trim().split('-').filter { it.isNotEmpty() }
    // "claude-opus-5-5" → "Claude Opus 5.5" (version numbers follow the family name).
    if (parts.size >= 3 && parts[0].equals("claude", ignoreCase = true) && parts.drop(2).all { p -> p.all(Char::isDigit) }) {
        return "Claude " + parts[1].replaceFirstChar { it.uppercase() } + " " + parts.drop(2).joinToString(".")
    }
    if (parts.size < 2 || !parts[0].equals("gpt", ignoreCase = true)) return id.trim()
    val words = parts.drop(2).joinToString(" ") { w -> w.replaceFirstChar { it.uppercase() } }
    return "GPT-${parts[1]}" + if (words.isEmpty()) "" else " $words"
}

/** Keep the version visible when Auto updates a model within the same family. */
fun modelChipName(id: String): String {
    val display = modelDisplayName(id)
    if (display.startsWith("Claude ")) return display.removePrefix("Claude ")
    return if (' ' in display) display.removePrefix("GPT-") else display
}

private fun zoned(millis: Long, zone: ZoneId): ZonedDateTime = Instant.ofEpochMilli(millis).atZone(zone)

private fun daysBetween(then: Long, now: Long, zone: ZoneId): Long =
    ChronoUnit.DAYS.between(zoned(then, zone).toLocalDate(), zoned(now, zone).toLocalDate())

/** Drawer sections in order: 오늘, 어제, 지난 7일, 이전; empty sections are left out. Keeps the input order inside each. */
fun groupConversations(list: List<Conversation>, now: Long, zone: ZoneId): List<Pair<String, List<Conversation>>> {
    val labels = listOf(tr("Today", "오늘"), tr("Yesterday", "어제"), tr("Previous 7 days", "지난 7일"), tr("Older", "이전"))
    val buckets = List(labels.size) { mutableListOf<Conversation>() }
    for (c in list) {
        val days = daysBetween(c.updatedAt, now, zone)
        val index = when {
            days <= 0 -> 0
            days == 1L -> 1
            days < 7 -> 2
            else -> 3
        }
        buckets[index] += c
    }
    return labels.indices.filter { buckets[it].isNotEmpty() }.map { labels[it] to buckets[it].toList() }
}

/** Drawer row time: "19:20" today, a weekday within the last 7 days, otherwise "10.25". */
fun conversationTime(updatedAt: Long, now: Long, zone: ZoneId): String {
    val t = zoned(updatedAt, zone)
    val days = daysBetween(updatedAt, now, zone)
    return when {
        days <= 0 -> "%02d:%02d".format(t.hour, t.minute)
        days < 7 -> weekday(t.dayOfWeek)
        else -> monthDay(t.toLocalDate())
    }
}

private fun monthDay(d: LocalDate) = if (Lang.korean) "${d.monthValue}.${d.dayOfMonth}" else if (Lang.chinese) "${d.monthValue}月${d.dayOfMonth}日" else if (Lang.other != null) monthDayIn(d) else MONTH_DAY_EN.format(d)

/** "12月3日", "3 dic", "3. Dez.", "3 дек." */
private fun monthDayIn(d: LocalDate): String =
    DateTimeFormatter.ofPattern(when (Lang.other) { "ja" -> "M月d日"; "de" -> "d. MMM"; else -> "d MMM" }, Lang.locale).format(d)
