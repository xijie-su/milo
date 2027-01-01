package com.phoneuse.agent

import com.phoneuse.model.InputItem
import com.phoneuse.screen.CompressedScreen
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Reads the touches of an answer the way they were meant, where taking them literally only cost another step. */
internal object TouchCalls {
    /**
     * A call written like a batch step, {"tool":"tap","args":{"x":1,"y":2}}: what is meant is plain, and sending it
     * back cost a turn in a game.
     */
    fun unwrapped(call: InputItem.FunctionCall): InputItem.FunctionCall {
        if (call.name !in STEP_TOOLS || "\"args\"" !in call.argumentsJson) return call
        val args = try {
            Json.parseToJsonElement(call.argumentsJson) as? JsonObject
        } catch (_: IllegalArgumentException) {
            null
        } ?: return call
        val inner = args["args"] as? JsonObject ?: return call
        if ((args.keys - "args").any { it != "tool" || (args["tool"] as? JsonPrimitive)?.content != call.name }) return call
        return call.copy(argumentsJson = inner.toString())
    }

    /**
     * On a screen that is only a picture, several touches sent as calls of one turn are one move (the cards, then Play).
     * Elsewhere only the first runs, because it may change the screen the others were aimed at; here that left a
     * card picked and the turn unplayed. They run as the batch they were meant to be.
     */
    fun oneMove(
        calls: List<InputItem.FunctionCall>, on: CompressedScreen?, acts: (InputItem.FunctionCall) -> Boolean = { it.name in STEP_TOOLS },
    ): List<InputItem.FunctionCall> {
        val touches = calls.filter(acts)
        if (on?.drawn != true || touches.size < 2 || touches.any { it.name !in PICTURE_STEPS }) return calls
        val actions = touches.map { c ->
            val args = try {
                Json.parseToJsonElement(c.argumentsJson) as? JsonObject
            } catch (_: IllegalArgumentException) {
                null
            } ?: return calls
            JsonObject(mapOf("tool" to JsonPrimitive(c.name), "args" to args))
        }
        val batch = touches[0].copy(name = "batch", argumentsJson = JsonObject(mapOf("actions" to JsonArray(actions))).toString())
        return calls.mapNotNull { if (it === touches[0]) batch else it.takeIf { c -> touches.none { t -> t === c } } }
    }

    private val PICTURE_STEPS = setOf("tap", "long_press", "swipe", "wait")
    private val STEP_TOOLS = PICTURE_STEPS + setOf("scroll", "press_key", "type_text", "open_app", "open_uri")
}
