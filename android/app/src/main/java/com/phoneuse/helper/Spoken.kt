package com.phoneuse.helper

import com.phoneuse.i18n.Lang

/** What was said, sorted out without asking the model. */
internal sealed interface Spoken {
    /** 叫停：不用先喊名字。 */
    data object Stop : Spoken

    /** 只喊了名字。 */
    data object Wake : Spoken

    /** 让助理歇着，等下次喊名字。 */
    data object Rest : Spoken

    /** 关掉助理。 */
    data object Close : Spoken

    /** 一句话；[named] 表示前面喊了名字，肯定是对助理说的。 */
    data class Words(val text: String, val named: Boolean) : Spoken

    companion object {
        private val EDGE = Regex("""^[\s\p{P}\p{S}]+|[\s\p{P}\p{S}]+$""")

        /** null：没听到真话。 */
        fun of(heard: String): Spoken? {
            val w = VoiceWords.now
            val text = trim(heard)
            if (text.none { it.isLetterOrDigit() } || w.hums.matches(text) || w.invented.containsMatchIn(text) || loops(text)) return null
            val begins = begins(text)
            // “关闭米洛”里的名字不在开头，先按整句认。
            if (CalledName.asMilo(core(text, w)) in w.closes) return Close
            val rest = if (begins >= 0) trim(text.substring(begins)) else text
            if (rest.isEmpty()) return Wake
            val core = core(rest, w)
            val whole = plain(rest)
            return when {
                whole in w.stops || core in w.stops -> Stop
                core in w.closes -> Close
                whole in w.rests || core in w.rests -> Rest
                else -> Words(rest, named = begins >= 0)
            }
        }

        /** 同一句连着三遍以上，是识别对着杂音编的（“我说是什么？我说是什么？我说是什么？”）。单个词连着说（“停停停”“快点快点快点”）是人话。 */
        private fun loops(text: String): Boolean {
            val parts = text.split(Regex("[\\s]*[\\p{P}\\p{S}]+[\\s]*")).map { it.trim().lowercase() }.filter { it.isNotEmpty() }
            return parts.size >= 3 && parts.first().length >= 4 && parts.distinct().size == 1
        }

        fun named(text: String) = begins(trim(text)) >= 0

        /** 开头喊了“米洛”或它现在的名字：后面的话从第几个字开始；没喊是 -1。 */
        private fun begins(text: String) = VoiceWords.now.name.find(text)?.let { it.range.last + 1 } ?: CalledName.end(text)

        /** 去掉开头喊的名字。 */
        fun unnamed(text: String) = trim(text).let { it.substring(maxOf(begins(it), 0)) }

        fun trim(text: String) = EDGE.replace(text.trim(), "")

        /** 话没说完就能断定是叫停的几种开头。 */
        fun surelyStop(soFar: String) = VoiceWords.now.surelyStop.containsMatchIn(plain(trim(soFar)))

        /** 干活时整句只有这么一两个字，多半是“停下”听岔了。 */
        fun soundsLikeStop(text: String) = VoiceWords.now.likeStop.matches(trim(text))

        /** 干活时说的这句明显是在改口或加码，不必再问模型。 */
        fun interjects(text: String) = VoiceWords.now.let { text.length <= it.short && it.interjects.containsMatchIn(plain(text)) }

        /** 去掉句首句尾的语气词：“好了停下吧”→“停下”。 */
        private fun core(text: String, w: VoiceWords) = trim(w.soft.replace(trim(plain(text)), ""))

        fun yes(text: String) = VoiceWords.now.yes.matches(plain(text))
        fun no(text: String) = VoiceWords.now.no.matches(plain(text))

        /** Lower case, straight apostrophes, single spaces, and Arabic without its vowel marks. */
        fun plain(text: String) = text.lowercase().replace('’', '\'').replace(Regex("[\u064B-\u0652]"), "").replace(Regex("\\s+"), " ")

        /** 麦克风听到的是不是助理自己刚念出来的 [said]：按相邻两字重合的多少判断。 */
        fun isEcho(heard: String, said: String): Boolean {
            val a = pairs(heard)
            val b = pairs(said).toSet()
            if (a.isEmpty()) return letters(heard).let { it.isNotEmpty() && it in letters(said) }
            return a.count { it in b } >= a.size * 0.6
        }

        private fun letters(text: String) = text.filter { it.isLetterOrDigit() }.lowercase()
        private fun pairs(text: String) = letters(text).windowed(2)

        /** 念出来的部分：去掉标记，取开头一两句。 */
        fun aloud(plain: String, max: Int = VoiceWords.now.aloud): String {
            val joint = VoiceWords.now.joint
            val line = plain.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.joinToString(joint) { it.trimEnd('。', '，', '：', ':', if (joint == ". ") '.' else '。') }
            if (line.length <= max) return line
            val cut = line.take(max)
            val end = cut.indices.lastOrNull { cut[it] in "。！？；!?;" || cut[it] == '.' && cut.getOrNull(it + 1) == ' ' } ?: -1
            return if (end >= 15) cut.take(end + 1) else cut.substringBeforeLast(if (joint == ". ") " " else joint.trim())
        }
    }
}

/** 说给模型听的把关规则：麦克风一直开着，不是每句话都在吩咐助理。 */
internal val GATEKEEPER: String get() = if (Lang.chinese) GATEKEEPER_ZH.replace("米洛", CalledName.shown) else """You guard the microphone of "${CalledName.shown}", a voice assistant on a phone. The microphone is always on: it hears the user's orders, and also the TV, videos, other people talking and the user thinking aloud.
Judge the newest sentence and answer with one letter only:
A The user tells the assistant to do something, asks it something, or adds to, corrects or answers what was just said
S The user wants the assistant to stop or to drop it
N Not meant for the assistant: TV, video, ads, news, streams, lyrics, talk with someone else, talking to oneself, fillers, scraps that make no sense
When unsure: A for short sentences that look like an order or a question, N for narration, dialogue and long speech."""

private const val GATEKEEPER_ZH = """你在手机里给语音助理"米洛"把关。麦克风一直开着，会听到用户的吩咐，也会听到电视、视频、旁人聊天和用户自言自语。
判断最新这句话，只输出一个字母：
A 用户在吩咐手机助理做事、提问，或接着刚才的话补充、纠正、回答助理
S 用户要助理停下或别做了
N 不是对助理说的：电视、视频、广告、新闻、直播、歌词、跟别人聊天、自言自语、语气词、听不懂的碎片
拿不准时：像命令或问题的短句选 A；叙述、对白、长篇大论选 N。"""
