package com.phoneuse.helper

import com.phoneuse.i18n.Lang
import java.text.Normalizer

/**
 * 助理现在叫什么，和从听写出来的字里认出这个名字。选了哪位秘书、或用户给起了什么名字，喊的就是哪个；“米洛”一直也行（[VoiceWords]）。
 *
 * 听写会用任何同音的字来写名字：里昂写成李昂、李扬。所以中文名按读音比；写出来的要是个平常词（立案、医生），
 * 或者和后面的字连成一个词（按那|个），就不算。别的文字容许拼写上的出入。和电脑版 names.py 一样，用同一份 names.txt。
 */
internal object CalledName {
    /** 由 PhoneUseApp 接到秘书的名字上；测试里直接给。空串：只叫米洛。 */
    @Volatile var source: () -> String = { "" }

    val now: String get() = tidy(source())

    /** 界面上、它自己说的名字。 */
    val shown: String get() = now.ifEmpty { Lang.milo }

    const val LONGEST = 16
    private const val EDGES = " '’·.-_"

    /** 用户敲的字能当名字用的部分：一行，不带引号和标点。 */
    fun tidy(typed: String): String =
        typed.map { if (it.isLetterOrDigit() || it in " '’·.-" || Character.getType(it) == Character.NON_SPACING_MARK.toInt()) it else ' ' }
            .joinToString("").split(' ').filter { it.isNotEmpty() }.joinToString(" ").take(LONGEST).trim { it in EDGES }

    enum class Trouble { SHORT, EVERYDAY }

    /** 这个名字喊起来会有什么麻烦：太短听不准，平常词会误叫醒。 */
    fun trouble(name: String): Trouble? {
        val letters = name.filter { it.isLetter() }
        return when {
            letters.isEmpty() -> null
            letters.length < (if (letters.any { it in '\u3040'..'\ud7af' }) 2 else 3) -> Trouble.SHORT
            name in data.words -> Trouble.EVERYDAY
            else -> null
        }
    }

    /**
     * 先告诉听写这个名字，它就更可能写对。英西法德只给名字的话，Whisper 会当成已经写过、把它漏掉，所以放在招呼里；
     * 日韩放在招呼里，杂音也会听成在喊它，所以只给名字。
     */
    fun hint(): String {
        val name = now.ifEmpty { return "" }
        return when (Lang.code) {
            "zh" -> "以下是普通话的句子，用简体中文书写。$name。"
            "en" -> "Hey $name, hello."
            "es" -> "Hola, $name, ¿qué tal?"
            "fr" -> "Bonjour $name, ça va ?"
            "de" -> "Hallo $name, wie geht's?"
            else -> "$name."
        }
    }

    /** [text] 开头喊了名字的话，后面的话从第几个字开始；没喊是 -1。 */
    fun end(text: String): Int {
        val name = now
        if (name.isEmpty()) return -1
        val hello = VoiceWords.now.hello.find(text)?.range?.last?.plus(1) ?: 0
        for (start in listOf(hello, 0).distinct()) {
            var at = skip(text, start)
            var found = -1
            repeat(3) {
                val stop = one(text, at, name)
                if (stop >= 0) skip(text, stop).let { at = it; found = it } else return@repeat
            }
            if (found >= 0) return found
        }
        return -1
    }

    /** “关掉里昂”→“关掉米洛”：名字在句尾的口令，和写死的那几句比。 */
    fun asMilo(text: String): String {
        val name = now
        if (name.isEmpty()) return text
        val at = text.indices.firstOrNull { it > 0 && text[it].isLetterOrDigit() && one(text, it, name) == text.length } ?: return text
        return text.substring(0, at) + if (Lang.chinese) "米洛" else "milo"
    }

    private fun skip(text: String, from: Int): Int = (from until text.length).firstOrNull { text[it].isLetterOrDigit() } ?: text.length

    private fun one(text: String, at: Int, name: String): Int {
        for (word in listOf(name) + data.heard[name].orEmpty()) {
            if (text.startsWith(word, at, ignoreCase = true)) {
                val stop = at + word.length
                if (apart(text, stop) || word.length > 1 && (han(word.last()) || kana(word.last()))) return stop
            }
        }
        if (name.all(::han)) return if (name.length > 1 && Lang.chinese) bySound(text, at, name) else -1
        if (name.all(::kana)) return byKana(text, at, name)
        if (name.any(::hangul)) {
            var stop = at
            while (stop < text.length && hangul(text[stop])) stop++
            // 안나야, 레온아
            for (cut in listOf(stop, stop - 1, stop - 2)) {
                if (cut > at && VOCATIVE.matches(text.substring(cut, stop)) && close(fold(text.substring(at, cut)), fold(name))) return stop
            }
            return -1
        }
        val want = WORD.findAll(name).map { it.value }.toList()
        if (want.isEmpty()) return -1
        val said = StringBuilder()
        var stop = at
        repeat(want.size) {
            while (stop < text.length && (text[stop].isWhitespace() || text[stop] in "'’·.-")) stop++
            val m = WORD.find(text, stop)?.takeIf { it.range.first == stop } ?: return -1
            said.append(m.value)
            stop = m.range.last + 1
        }
        return if (close(spelt(said.toString()), spelt(want.joinToString("")))) stop else -1
    }

    private fun bySound(text: String, at: Int, name: String): Int {
        val stop = at + name.length
        if (stop > text.length) return -1
        var before = ""
        for (i in name.indices) {
            val want = data.sound[name[i]]
            val got = data.sound[text[at + i]]
            if (name[i] != text[at + i] && (want == null || got == null || !alike(want, got, before))) return -1
            before = want.orEmpty()
        }
        val runsOn = stop < text.length && "${text[stop - 1]}${text[stop]}" in data.words
        return if (text.substring(at, stop) in data.words || runsOn) -1 else stop
    }

    private fun alike(want: String, got: String, before: String): Boolean {
        // “li ang”连着说就成了“li yang”。
        val glide = if (want[0] in "aoe") when (before.lastOrNull()) { 'i' -> "y"; 'u', 'o' -> "w"; else -> "" } else ""
        return blur(got) == blur(want) || glide.isNotEmpty() && blur(got) == glide + blur(want)
    }

    /** 很多人不分的音：zh/z、ch/c、sh/s，和 a、e、i 后面的 ng/n。 */
    private fun blur(sound: String) = sound.replace(FLAT, "$1").replace(NASAL, "n")

    private fun byKana(text: String, at: Int, name: String): Int {
        fun flat(s: String) = s.filter { it != 'ー' }.map { if (it in '\u3041'..'\u3096') it + 0x60 else it }.joinToString("")
        for (stop in at + 1..minOf(text.length, at + name.length + 2)) {
            if (flat(text.substring(at, stop)) == flat(name) && text.getOrNull(stop) != 'ー') {
                // あんな 是个平常词，アンナ 才是名字。
                val same = text[at] in '\u30a1'..'\u30ff' == name[0] in '\u30a1'..'\u30ff'
                return if (same || apart(text, stop)) stop else -1
            }
        }
        return -1
    }

    /** 用字母写的名字，同一个音的几种写法写成一样。 */
    private fun spelt(word: String): String {
        val s = fold(word).replace("ph", "f").replace("ck", "k").replace("h", "")
        return s.map { when (it) { 'c', 'q' -> 'k'; 'y' -> 'i'; 'z' -> 's'; 'w' -> 'v'; else -> it } }.joinToString("").replace(DOUBLED, "$1")
    }

    private fun fold(word: String) = Normalizer.normalize(word.lowercase(), Normalizer.Form.NFD).replace(MARKS, "").replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا')

    /** 一样，或者名字够长、只差一个字母。 */
    private fun close(a: String, b: String): Boolean {
        if (a == b) return true
        if (minOf(a.length, b.length) < 5 || kotlin.math.abs(a.length - b.length) > 1 || a[0] != b[0]) return false
        val i = a.indices.firstOrNull { it >= b.length || a[it] != b[it] } ?: a.length
        val x = a.drop(i)
        val y = b.drop(i)
        return x.drop(1) == y.drop(1) || x.drop(1) == y || x == y.drop(1)
    }

    private fun apart(text: String, at: Int) = at >= text.length || !text[at].isLetterOrDigit()
    private fun han(c: Char) = c in '\u3400'..'\u9fff'
    private fun kana(c: Char) = c in '\u3041'..'\u30ff'
    private fun hangul(c: Char) = c in '\uac00'..'\ud7af'

    private val WORD = Regex("(?:(?![\\u3040-\\u30ff\\u3400-\\u9fff\\uac00-\\ud7af])[\\p{L}\\p{M}])+(?:['’]\\p{L}+)?")
    private val VOCATIVE = Regex("(?:이?야|아|씨|님)?")
    private val FLAT = Regex("^([zcs])h")
    private val NASAL = Regex("(?<=[aei])ng$")
    private val DOUBLED = Regex("(.)\\1+")
    private val MARKS = Regex("\\p{Mn}+")

    private class Data(val sound: Map<Char, String>, val words: Set<String>, val heard: Map<String, List<String>>)

    private val data: Data by lazy {
        val sound = HashMap<Char, String>(10_000)
        val words = HashSet<String>(50_000)
        val heard = HashMap<String, List<String>>()
        var part = ""
        CalledName::class.java.getResourceAsStream("/names.txt")?.bufferedReader()?.useLines { lines ->
            for (line in lines) {
                if (line.startsWith("#") || line.isEmpty()) continue
                if (line.startsWith("[")) { part = line; continue }
                val cells = line.split(' ')
                when (part) {
                    "[sounds]" -> cells[1].forEach { sound[it] = cells[0] }
                    "[words]" -> cells[1].forEach { words += cells[0] + it }
                    "[words3]" -> words += cells
                    else -> heard[cells[0]] = cells.drop(1)
                }
            }
        }
        Data(sound, words, heard)
    }
}
