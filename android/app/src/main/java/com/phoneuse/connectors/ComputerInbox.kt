package com.phoneuse.connectors

import com.phoneuse.overlay.DockCard
import com.phoneuse.risk.RiskCategory
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

/**
 * The other way round from [ComputerTools]: the user's computers hand this phone a task. Nothing can reach a phone from
 * outside, so while the floating helper is on it keeps asking the user's own server for work.
 *
 * Questions go to the computer that sent the task, where the user is. Payments and account steps do not: only a tap on
 * this phone answers those, as always.
 */
class ComputerInbox(
    private val tools: ComputerTools,
    private val phone: Phone,
    private val pause: suspend (Long) -> Unit = { delay(it) },
) {
    interface Phone {
        /** Why no task can start now, for the user at the computer; null when one can. */
        fun blocked(): String?
        fun begin(text: String): Boolean
        fun running(): Boolean
        fun stop()
        fun card(): DockCard?
        fun answer(card: Long, yes: Boolean)
    }

    @Volatile private var job: Long? = null
    @Volatile private var reply: String? = null
    private var last: Long? = null

    /** The run's answer. True: a computer asked, so it goes back there and is not read aloud here. */
    fun took(answer: String): Boolean = (job != null).also { if (it) reply = answer }

    val serving: Boolean get() = job != null

    suspend fun serve(): Unit = coroutineScope {
        while (true) {
            val told = try {
                tools.send { put("op", "inbox"); put("wait", WAIT_S); job?.let { put("doing", it) } }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
            if (told == null) {
                pause(RETRY_MS)
                continue
            }
            (told["task"] as? JsonObject)?.let { task ->
                val id = task.long("id")
                val text = task.text("text")
                // Given twice when the first answer got lost on the way.
                if (id != null && text.isNotEmpty() && id != last) {
                    last = id
                    launch { work(id, text) }
                } else {
                    pause(500)
                }
            }
            told["stop"]?.let { if ((it as? JsonPrimitive)?.longOrNull == job) phone.stop(); pause(500) }
            (told["answer"] as? JsonObject)?.let { said ->
                val card = phone.card()
                if (card is DockCard.Confirm && forwarded(card) && said.text("confirm_id") == card.id.toString()) {
                    phone.answer(card.id, (said["approved"] as? JsonPrimitive)?.booleanOrNull == true)
                }
            }
        }
    }

    private suspend fun work(id: Long, text: String) {
        phone.blocked()?.let { return report(id, "stopped", it) }
        reply = null
        job = id
        tools.serving = true // it must not hand the task straight back
        try {
            if (!phone.begin(text)) return report(id, "stopped", com.phoneuse.i18n.cn("手机没能开始，请再派一次"))
            report(id, "running")
            var asked: Long? = null
            while (phone.running()) {
                val card = phone.card()
                if (card?.id != asked) {
                    asked = card?.id
                    when {
                        card is DockCard.Confirm && forwarded(card) -> report(id, "confirm") {
                            putJsonObject("confirm") { put("id", card.id.toString()); put("summary", card.summary) }
                        }
                        else -> report(id, "running")
                    }
                }
                delay(200)
            }
            val answer = reply
            if (answer == null) report(id, "stopped", com.phoneuse.i18n.cn("手机上停下了")) else report(id, "done", answer)
        } finally {
            job = null
            tools.serving = false
        }
    }

    private fun forwarded(card: DockCard.Confirm) = card.category != RiskCategory.MONEY && card.category != RiskCategory.SECURITY

    /** Tried a few times: a result lost on the way would leave the computer waiting. */
    private suspend fun report(id: Long, state: String, result: String = "", more: JsonObjectBuilder.() -> Unit = {}) {
        repeat(4) {
            try {
                tools.send { put("op", "report"); put("id", id); put("state", state); put("result", result); more() }
                return
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                pause(2_000)
            }
        }
    }

    private fun JsonObject.text(key: String) = (this[key] as? JsonPrimitive)?.contentOrNull?.trim().orEmpty()
    private fun JsonObject.long(key: String) = (this[key] as? JsonPrimitive)?.longOrNull

    private companion object {
        const val WAIT_S = 40
        const val RETRY_MS = 15_000L
    }
}
