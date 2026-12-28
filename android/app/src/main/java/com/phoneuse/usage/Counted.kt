package com.phoneuse.usage

import com.phoneuse.app.AppGraph
import com.phoneuse.model.InputItem
import com.phoneuse.model.ModelClient
import com.phoneuse.model.ModelTurn
import com.phoneuse.model.ToolSpec
import com.phoneuse.model.WebSearchCall

/**
 * A client for calls outside a run's own loop (quick answers, suggestions, routine drafts, photos): each answer goes
 * into the usage book as it comes. A run counts its own steps when it ends (AgentRunner.endRun).
 */
class Counted(private val inner: ModelClient, private val record: suspend (turn: ModelTurn, millis: Long) -> Unit) : ModelClient by inner {
    private suspend inline fun counted(ask: () -> ModelTurn): ModelTurn {
        val asked = System.nanoTime()
        return ask().also { record(it, (System.nanoTime() - asked) / 1_000_000) }
    }

    override suspend fun next(instructions: String, input: List<InputItem>, tools: List<ToolSpec>, onTextDelta: (String) -> Unit): ModelTurn =
        counted { inner.next(instructions, input, tools, onTextDelta) }

    override suspend fun next(
        instructions: String,
        input: List<InputItem>,
        tools: List<ToolSpec>,
        onTextDelta: (String) -> Unit,
        onSearch: (WebSearchCall) -> Unit,
    ): ModelTurn = counted { inner.next(instructions, input, tools, onTextDelta, onSearch) }
}

/** [model] is the name asked for; an expert behind a stand-in name goes by what the server says it is. */
fun ModelClient.counted(kind: RequestKind, model: String, expert: Boolean = false): ModelClient = Counted(this) { turn, millis ->
    AppGraph.usage.record(
        kind, inputTokens = turn.usage?.inputTokens ?: 0, outputTokens = turn.usage?.outputTokens ?: 0,
        model = (if (expert) turn.model else null) ?: model, expert = expert, millis = millis,
    )
}
