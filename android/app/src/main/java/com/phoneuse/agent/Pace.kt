package com.phoneuse.agent

import com.phoneuse.model.ToolSpec
import com.phoneuse.screen.CompressedScreen
import com.phoneuse.screen.CoordinateRangeException
import com.phoneuse.screen.PictureLook
import kotlinx.serialization.json.JsonObject

/**
 * 玩游戏的节奏：开局想透、定好打法，之后一眼一手；连着点不动，就再想透一次、换个办法。
 * 只改“最多想多少字”，不改思考档位：档位写在提示词开头，一改，模型就得把整段记录从头再读一遍。
 */
class Pace {
    enum class Kind(val wire: String, val think: Int?) { TURNS("turns", TURNS_THINK), LIVE("live", LIVE_THINK), PUZZLE("puzzle", null) }

    /** 只在自己回合才有的按钮：在哪儿、当时什么样。 */
    class Spot(private val look: PictureLook, private val fx: Double, private val fy: Double) {
        fun isMine(now: PictureLook) = look.sameAt(now, fx, fy)
    }

    @Volatile var kind: Kind? = null
        private set
    var spot: Spot? = null
        private set
    private var pictures = 0
    private var stuck = 0
    private var lost = 0
    @Volatile private var deep = true
    @Volatile private var playing = false

    /**
     * 这一步最多想多少字；null = 不另设限。第一眼和卡住时多想，但也有数：轮到自己只有十几二十秒，想完就过了。
     * 之后只有模型自己说了这是游戏才限得紧：别的只画一张图的应用照旧想透。
     */
    fun limit(): Int? = when {
        !playing || kind == Kind.PUZZLE -> null
        deep -> OPENING_THINK
        else -> kind?.think
    }

    fun plan(kind: Kind, spot: Spot?) {
        this.kind = kind
        this.spot = spot
        lost = 0
        stuck = 0
    }

    /** 新的一句吩咐：下一步想透再动。 */
    fun instructed() {
        deep = true
    }

    /** 走完一步看到的画面。返回要对模型说的话，没有就是 null。 */
    fun saw(screen: CompressedScreen?, unmoved: Boolean): String? {
        if (screen == null) return null
        if (!screen.drawn) {
            playing = false
            deep = true
            stuck = 0
            return null
        }
        val first = pictures++ == 0
        playing = true
        stuck = if (unmoved) stuck + 1 else 0
        // 第一次见到这种画面，和连着两下没动静时，都值得好好想一次。
        deep = first || stuck >= STUCK
        return when {
            first -> NOTE
            stuck == STUCK -> STUCK_NOTE
            else -> null
        }
    }

    /** 等自己回合的结果。按钮认错了会每次都白等，连着两回就不再等。返回要对模型说的话。 */
    fun waited(back: Boolean): String? {
        if (back) {
            lost = 0
            return null
        }
        if (++lost < LOST) return "(the turn button has not come back yet)"
        spot = null
        lost = 0
        return "(the turn button did not come back twice, so it is no longer waited for; give it again with ${GamePlanModule.NAME} when you see it)"
    }

    companion object {
        /** 约 8 秒。不设限时开局想了 17 秒，头一手就超时。 */
        const val OPENING_THINK = 2_400
        /** 试过 400：看错牌、超时；1,200：出得一样多，每步多等两秒。 */
        const val TURNS_THINK = 700
        const val LIVE_THINK = 250
        private const val STUCK = 2
        private const val LOST = 2

        const val NOTE = "This app draws its screen itself, so there is only the picture. If it is a game, first settle how to play it: send " +
            "${GamePlanModule.NAME} in the same response as your next action, before the first move. Then be quick, others may be waiting and turns " +
            "run out: one look, one move. Put every touch of one move into one batch (for cards: each card, then the play button); on a picture they " +
            "run back to back. Every result already brings the new picture: do not ask for a screenshot. Only x and y work here, there are no element numbers. Do not go over the hand or the rules again when the move is plain. " +
            "When the choice is not plain and the game has a hint button, take its move: hint and play in one batch. A touch that did not do what you wanted: change something, do not just repeat it."

        const val STUCK_NOTE = "Two touches in a row changed nothing. Your way does not fit this picture: look at it afresh and do it differently " +
            "(another part of the card or button, one touch at a time, a drag instead of a tap, closing what lies on top, or waiting). " +
            "Send ${GamePlanModule.NAME} again when the plan itself was wrong."
    }
}

/** game_plan：开局先定打法，以后不灵了随时改。模型自己写的话留在记录里，后面的步骤照着打。 */
internal class GamePlanModule(private val pace: Pace) : ToolModule {
    override val specs: List<ToolSpec> = listOf(
        ToolSpec(
            NAME,
            "Settle how to play the game on the screen, or change it when it does not work. Send it together with an action, never alone.",
            schema(
                listOf("kind", "plan"),
                mapOf(
                    "kind" to enumProp(
                        "turns: the picture waits for you (cards, chess, most board games). live: things move by themselves and seconds count. " +
                            "puzzle: no hurry, every move needs working out.",
                        Pace.Kind.entries.map { it.wire },
                    ),
                    "plan" to str("In a few short lines, for yourself: which game, what winning takes, what each button does, how you pick a move at a glance."),
                    "turn_x" to prop("integer", "Only for turns, and only when it is your turn now: x of the middle of the button you play with, one that shows only " +
                        "on your turn. After each move you then get the next picture when that button is back."),
                    "turn_y" to prop("integer", "y of that button."),
                ),
            ),
        ),
    )

    /** 模型自己的话。 */
    override val userText: Set<String> = setOf(NAME)

    override suspend fun run(name: String, args: JsonObject, context: ToolContext): ToolResult {
        val kind = Pace.Kind.entries.firstOrNull { it.wire == args.str("kind") } ?: throw ArgException("kind must be turns, live or puzzle")
        val screen = context.screen
        val space = screen?.space
        val x = args.int("turn_x")
        val y = args.int("turn_y")
        val spot = if (kind != Pace.Kind.TURNS || x == null || y == null || space == null) null else screen.look?.let { look ->
            try {
                Pace.Spot(look, space.xToDisplay(x, "turn_x").toDouble() / screen.displayWidth, space.yToDisplay(y, "turn_y").toDouble() / screen.displayHeight)
            } catch (_: CoordinateRangeException) {
                null
            }
        }
        pace.plan(kind, spot)
        return ToolResult("OK" + if (spot != null) ": after each move you get the picture when that button is back" else "", null, null, null, fact = ActionFact.Returned)
    }

    companion object {
        const val NAME = "game_plan"
    }
}
