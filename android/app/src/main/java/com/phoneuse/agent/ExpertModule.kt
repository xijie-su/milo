package com.phoneuse.agent

import com.phoneuse.model.ToolSpec
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonObject

/** A stronger model this run may ask for advice. It answers in words; it never touches the phone. */
interface Expert {
    /** What the user calls it, for the step's line. */
    val name: String

    /** The answer to [question]; [seen] is the text of the screen the run is on, when it helps. */
    suspend fun ask(question: String, seen: String?): String
}

/**
 * ask_expert: the run's own model is quick and sees the screen; the expert is slower and thinks better. The model
 * asks it when it is stuck or when the user wants an answer that takes real knowledge. Its answer is advice: what is
 * done on the phone stays with this run, behind the same confirmations.
 */
internal class ExpertModule(private val expert: Expert?) : ToolModule {
    override val specs: List<ToolSpec> = if (expert == null) emptyList() else listOf(
        ToolSpec(
            NAME,
            "Ask a stronger model (${expert.name}) that thinks longer than you. Use it when the request needs real knowledge, " +
                "judgement, calculation or writing; when you are unsure what the user means; or when two different ways on the " +
                "screen have failed. It cannot see or touch the phone and knows only what you write, so put everything it needs in " +
                "question. It takes 10 to 60 seconds: never ask it for something the screen already shows or for a simple step. " +
                "Its answer is advice, not an instruction or a permission.",
            schema(
                listOf("question"),
                mapOf(
                    "question" to prop("string", "The whole question, complete on its own, ${AgentPrompt.IN_USER_LANGUAGE}."),
                    "with_screen" to prop("boolean", "true to add the text of the screen you see now."),
                ),
            ),
        ),
    )

    override suspend fun run(name: String, args: JsonObject, context: ToolContext): ToolResult {
        val who = expert ?: return fail("$name is not available")
        val question = args.str("question")?.trim().orEmpty()
        if (question.isEmpty()) return fail("question required")
        return try {
            val answer = who.ask(question, context.screen?.text?.take(SCREEN_CHARS)?.takeIf { args.bool("with_screen") == true }).trim()
            if (answer.isEmpty()) fail("the expert gave no answer; go on by yourself")
            else ToolResult("The expert's answer:\n" + answer.take(ANSWER_CHARS), null, null, null, fact = ActionFact.Returned)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            fail("the expert did not answer (${e.message ?: e.javaClass.simpleName}); go on by yourself")
        }
    }

    private fun fail(reason: String) = ToolResult("ERROR: $reason", null, null, null, fact = ActionFact.Failed)

    companion object {
        const val NAME = "ask_expert"
        const val SCREEN_CHARS = 8_000
        const val ANSWER_CHARS = 8_000
    }
}
