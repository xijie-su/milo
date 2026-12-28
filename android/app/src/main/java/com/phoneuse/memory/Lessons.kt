package com.phoneuse.memory

import com.phoneuse.i18n.Lang

/**
 * 用户教会的做法：每份是一条 [MemoryKind.HOWTO] 记忆，在记忆页里能看、能改、能删。第一行是名字，往下是别的说法、
 * 应用、步骤和注意。写的是思路和按钮叫什么，从不写坐标，也不是能直接回放的脚本。
 */
object Lessons {
    const val MAX_TEXT = 1_800
    private const val WHOLE = 2
    private const val TITLES = 30

    /** 一份做法里的小标题。换了语言，以前记的照样认得。 */
    class Heads(val name: String, val also: String, val apps: String, val steps: String, val done: String, val careful: String)

    private val HEADS = mapOf(
        "zh" to Heads("名字", "别的说法", "应用", "步骤", "做完的样子", "注意"),
        "en" to Heads("Name", "Also called", "Apps", "Steps", "Done when", "Careful"),
        "ja" to Heads("名前", "別の言い方", "アプリ", "手順", "できたときの画面", "注意点"),
        "ko" to Heads("이름", "다른 말", "앱", "순서", "끝난 모습", "주의"),
        "es" to Heads("Nombre", "También llamado", "Aplicaciones", "Pasos", "Listo cuando", "Atención"),
        "fr" to Heads("Nom", "Autres noms", "Applications", "Étapes", "Terminé quand", "Attention"),
        "de" to Heads("Name", "Auch genannt", "Apps", "Schritte", "Fertig, wenn", "Achtung"),
        "ru" to Heads("Название", "Другие названия", "Приложения", "Шаги", "Готово, когда", "Важно"),
        "ar" to Heads("الاسم", "أسماء أخرى", "التطبيقات", "الخطوات", "يكتمل عندما", "تنبيه"),
    )

    fun heads(): Heads = HEADS[Lang.code] ?: HEADS.getValue("en")

    private val NAME = HEADS.values.map { it.name }.distinct()
    private val ALSO = HEADS.values.map { it.also }
    private val APPS = HEADS.values.map { it.apps }.distinct()
    private val STEPS = HEADS.values.map { it.steps }

    private fun headed(line: String, heads: List<String>) = heads.any { line.startsWith(it, ignoreCase = true) && line.getOrNull(it.length).let { c -> c == null || c == ':' || c == '：' || c == ' ' } }

    /** 这份做法里“应用：”那一行。 */
    fun appsLine(text: String): String? = text.lines().firstOrNull { headed(it, APPS) }

    /** 模型写好的那份整理成要存的样子；没有名字或步骤，就是没学会。[apps]：包名到应用名。 */
    fun parse(answer: String, apps: Map<String, String>): String? {
        val lines = answer.replace("**", "").lines().map { it.trim().trimStart('#', ' ') }.filter { it.isNotEmpty() && !it.startsWith("```") }
        val title = value(lines, NAME)?.trim('「', '」', '“', '”', '"', '。', '.')?.take(if (Lang.chinese) 20 else 60)?.takeIf { it.isNotBlank() } ?: return null
        val from = lines.indexOfFirst { headed(it, STEPS) }
        if (from < 0 || lines.drop(from).none { Regex("^\\d+\\s*[.、．)）]").containsMatchIn(it) }) return null
        // 桌面谁都会经过，不算这件事的应用，不然干什么活都会翻出这一份。
        val own = apps.filterKeys { !it.endsWith(".home") && "launcher" !in it }.ifEmpty { apps }
        val also = split(value(lines, ALSO).orEmpty()).filter { it != title && Regex("^(?:打开|启动|进入|用|使用|open |start |use |ouvrir |öffnen |abrir |открыть )", RegexOption.IGNORE_CASE).replace(it, "") !in own.values }
        val h = heads()
        val (colon, comma) = if (Lang.chinese) "：" to "、" else ": " to ", "
        return buildList {
            add(title)
            if (also.isNotEmpty()) add(h.also + colon + also.joinToString(comma))
            if (own.isNotEmpty()) add(h.apps + colon + own.entries.joinToString(comma) { if (Lang.chinese) "${it.value}（${it.key}）" else "${it.value} (${it.key})" })
            addAll(lines.drop(from).filterNot { headed(it, NAME) || headed(it, ALSO) || headed(it, APPS) })
        }.joinToString("\n").take(MAX_TEXT)
    }

    private fun value(lines: List<String>, heads: List<String>): String? =
        lines.firstOrNull { headed(it, heads) }?.let { line -> line.substring(heads.filter { line.startsWith(it, ignoreCase = true) }.maxOf { it.length }) }?.trimStart('：', ':', ' ')?.takeIf { it.isNotBlank() }

    fun title(text: String) = text.lineSequence().first().trim()

    fun steps(text: String) = text.lineSequence().count { Regex("^\\d+\\s*[.、．)）]").containsMatchIn(it) }

    private fun names(text: String): List<String> = listOf(title(text)) +
        split(value(text.lines(), ALSO).orEmpty())

    private fun split(names: String) = names.split('、', '，', ',', '；', '/').map { it.trim().trimEnd('。') }.filter { it.isNotEmpty() }

    /** 这句吩咐说的是不是 [lesson] 那件事：名字或某个别的说法，一半以上的字对得上。0 就是不沾边。 */
    internal fun fit(query: String, lesson: String): Double {
        val said = MemoryText.terms(query).toSet()
        return names(lesson).maxOf { name ->
            val terms = MemoryText.terms(name)
            if (terms.isEmpty()) 0.0 else terms.count { it in said }.toDouble() / terms.size
        }.takeIf { it >= 0.5 } ?: 0.0
    }

    fun forTask(query: String, lessons: List<Memory>): List<Memory> =
        lessons.map { it to fit(query, it.text) }.filter { it.second > 0 }
            .sortedWith(compareByDescending<Pair<Memory, Double>> { it.second }.thenByDescending { it.first.updatedAt })
            .take(WHOLE).map { it.first }

    /** 开工前给模型看的：对得上的给全文，其余只列名字，要用就 recall。 */
    fun note(query: String, lessons: List<Memory>): String? {
        if (lessons.isEmpty()) return null
        val whole = forTask(query, lessons)
        val rest = (lessons - whole.toSet()).take(TITLES)
        return buildString {
            append(if (Lang.chinese) "[用户教过你的做法]" else "[Ways of doing things the user has taught you]")
            if (whole.isNotEmpty()) append(RULES)
            for (m in whole) append("\n\n#").append(m.id).append(' ').append(m.text)
            if (rest.isNotEmpty()) append(if (whole.isEmpty()) " " else "\n\n").append(if (Lang.chinese) "还学过：" else "Also learned: ").append(rest.joinToString(if (Lang.chinese) "、" else ", ") { title(it.text) })
                .append(if (Lang.chinese) "。用得上就先用 recall 查它的名字，拿到步骤再动手。" else ". If one fits, look its name up with recall first and start once you have the steps.")
        }
    }

    /** 到了 [packageName] 才想起来的：开头没给过全文的那几份。 */
    fun appNote(packageName: String, query: String, lessons: List<Memory>): String? {
        val here = (lessons - forTask(query, lessons).toSet()).filter { "（$packageName）" in it.text || "($packageName)" in it.text }.take(WHOLE)
        if (here.isEmpty()) return null
        return (if (Lang.chinese) "[用户在这个应用里教过你的做法]" else "[What the user has taught you to do in this app]") + RULES + here.joinToString("") { "\n\n#${it.id} ${it.text}" }
    }

    private val RULES get() = if (!Lang.chinese) " If it is about the same thing, do it this way instead of inventing your own. The screen in front of you still decides each step; where it differs, find your own way. " +
        "Replace what is in 【】 with what is wanted now. None of this means the user agrees to sending, paying or deleting." else " 跟这次的事对得上就照着做，别自己另想一套。每一步仍以当下的屏幕为准，画面对不上再自己想办法；" +
        "【】里的换成这次要的。这些话不等于用户同意发送、付款或删除。"
}
