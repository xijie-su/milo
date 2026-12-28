package com.phoneuse.bubble

/** One line of the conversation in the panel. */
internal data class TalkLine(val id: Long, val from: From, val text: String) {
    enum class From { USER, SKYDIVE, NOTICE }
}

/** Everything the bubble shows, apart from the confirmation card. Changed only through the functions here. */
internal data class BubbleState(
    val open: Boolean = false,
    val running: Boolean = false,
    val voice: Boolean = false,
    val busy: Boolean = false,
    val status: String = "",
    /** Whose bubble it is, and what it says of itself while nothing runs. */
    val name: String = "Milo",
    val resting: String = "",
    val talk: List<TalkLine> = emptyList(),
    /** Shown beside the orb for a while; its id, so a newer line is never hidden by an older timer. */
    val peek: Long? = null,
    /** The line still being spoken. */
    private val draft: Long? = null,
    private val nextId: Long = 0,
) {
    val peeked: TalkLine? get() = peek?.let { id -> talk.firstOrNull { it.id == id } }

    /** Nothing to read: the orb may slip half into the edge of the screen, also while it listens or works. */
    val idle: Boolean get() = !open && peeked == null

    fun said(text: String) = add(TalkLine.From.USER, text, peek = false)

    /** [update] replaces its last line: the service writes its status labels word by word. */
    fun replied(text: String, update: Boolean = false): BubbleState {
        val last = talk.lastOrNull()
        if (update && last?.from == TalkLine.From.SKYDIVE) return copy(talk = talk.dropLast(1) + last.copy(text = text.trim()), peek = last.id)
        return add(TalkLine.From.SKYDIVE, text, peek = true)
    }

    /** The user's words while they are still being spoken; the next call replaces them. */
    fun hearing(text: String): BubbleState {
        val last = talk.lastOrNull()
        if (last == null || last.id != draft) return add(TalkLine.From.USER, text, peek = true).let { it.copy(draft = it.talk.lastOrNull()?.id) }
        return copy(talk = talk.dropLast(1) + last.copy(text = text.trim()), peek = if (open) null else last.id)
    }

    /** The words are final: they stay in the conversation, or go when they were not meant for us. */
    fun heard(keep: Boolean): BubbleState =
        if (keep || talk.lastOrNull()?.id != draft) copy(draft = null) else copy(talk = talk.dropLast(1), draft = null, peek = null)

    /** Something the app has to say: why a session ended or could not start. */
    fun noticed(text: String) = add(TalkLine.From.NOTICE, text, peek = true)

    fun peekOver(id: Long) = if (peek == id) copy(peek = null) else this

    fun opened() = copy(open = true, peek = null)

    fun closed() = copy(open = false)

    private fun add(from: TalkLine.From, text: String, peek: Boolean): BubbleState {
        val line = text.trim()
        if (line.isEmpty()) return this
        // Over the open panel the line is already in view.
        return copy(talk = (talk + TalkLine(nextId, from, line)).takeLast(KEPT), peek = if (peek && !open) nextId else null, nextId = nextId + 1)
    }

    companion object {
        const val KEPT = 60

        /** Long enough to read [text] twice. */
        fun peekMillis(text: String): Long = (4_000L + text.length * 110L).coerceIn(6_000L, 24_000L)
    }
}
