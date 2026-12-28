package com.phoneuse.i18n

import java.util.concurrent.ConcurrentHashMap

/**
 * The words of one language, from `resources/i18n/<code>.tsv`: source text, a tab, the translation. The source is what the
 * code passes to [tr] (English) or [cn] (Chinese). A sentence with something filled in is one line too, with {0}, {1}… in its
 * place ("Paste your {0} API key"), so callers need no format arguments: they pass the finished sentence and it is recognised.
 * Written and checked by tools/i18n.py.
 */
internal class Phrasebook(lines: Sequence<String>) {
    private class Pattern(val regex: Regex, val order: List<Int>, val text: String)

    private val exact = HashMap<String, String>()
    private val patterns: List<Pattern>
    private val found = ConcurrentHashMap<String, String>()

    init {
        val open = ArrayList<Pair<Int, Pattern>>()
        for (line in lines) {
            val tab = line.indexOf('\t')
            if (tab <= 0) continue
            val from = plain(line.substring(0, tab))
            val to = plain(line.substring(tab + 1))
            val holes = HOLE.findAll(from).toList()
            if (holes.isEmpty()) {
                exact[from] = to
                continue
            }
            val regex = buildString {
                var at = 0
                for (hole in holes) {
                    append(Regex.escape(from.substring(at, hole.range.first))).append("([\\s\\S]*?)")
                    at = hole.range.last + 1
                }
                append(Regex.escape(from.substring(at)))
            }
            open += HOLE.replace(from, "").length to Pattern(Regex(regex), holes.map { it.groupValues[1].toInt() }, to)
        }
        // The most said in fixed words wins: "{0} more photos" before "{0} more".
        patterns = open.sortedByDescending { it.first }.map { it.second }
    }

    val size get() = exact.size + patterns.size

    /** The translation of a finished sentence; null when there is none. */
    fun find(text: String): String? {
        exact[text]?.let { return it }
        found[text]?.let { return it.ifEmpty { null } }
        val made = patterns.firstNotNullOfOrNull { p ->
            p.regex.matchEntire(text)?.let { m -> HOLE.replace(p.text) { hole -> m.groupValues.getOrElse(p.order.indexOf(hole.groupValues[1].toInt()) + 1) { "" } } }
        }
        if (found.size > KEPT) found.clear()
        found[text] = made.orEmpty()
        return made
    }

    companion object {
        private val HOLE = Regex("\\{(\\d)\\}")
        private const val KEPT = 500
        private val books = ConcurrentHashMap<String, Phrasebook>()

        /** Languages that come only from a file; English, Korean, Chinese and Arabic also have words in the code. */
        val FROM_FILE = setOf("ja", "es", "fr", "de", "ru")

        fun of(code: String): Phrasebook = books.getOrPut(code) {
            val file = Phrasebook::class.java.getResourceAsStream("/i18n/$code.tsv")
            file?.bufferedReader()?.use { Phrasebook(it.readLines().asSequence()) } ?: Phrasebook(emptySequence())
        }

        private fun plain(text: String): String {
            if ('\\' !in text) return text
            val out = StringBuilder()
            var i = 0
            while (i < text.length) {
                val c = text[i++]
                if (c != '\\' || i == text.length) out.append(c) else out.append(when (val e = text[i++]) { 'n' -> '\n'; 't' -> '\t'; else -> e })
            }
            return out.toString()
        }
    }
}
