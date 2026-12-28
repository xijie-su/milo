package com.phoneuse.agent

import com.phoneuse.chat.PlanRevision
import com.phoneuse.chat.PlanStatus

/** 复杂的命令先拆成清单再动手；清单没做完不许收工。 */
object LongTask {
    private val JOINS = Regex("然后|接着|再把|再去|再帮|之后|最后|并且|同时|顺便|另外|分别|还要|首先|第[一二三四五六七八九]步?|\\bthen\\b|\\bafter that\\b|\\bfinally\\b|\\balso\\b|\\bfirst\\b", RegexOption.IGNORE_CASE)
    private val WIDE = Regex(
        "每个|每一|每天|每条|所有|全部|批量|逐个|挨个|一个一个|各个|整理|清理|对比|比较|汇总|统计|攻略|规划|安排|日常|任务|\\beach\\b|\\bevery\\b|\\ball the\\b|\\bone by one\\b|\\bcompare\\b|\\borganize\\b|\\bclean up\\b|\\bplan\\b",
        RegexOption.IGNORE_CASE,
    )
    private val LISTED = Regex("(?m)^\\s*(?:\\d{1,2}[.、)）]|[-•*])\\s*\\S")

    /** 贴进来的长文章不是命令。 */
    private const val PASTED = 1_500

    /** 这句话是不是有好几件事、或者一件要做很多遍的事。宁可漏掉，也不让“开灯”这种话多等。 */
    fun complex(text: String): Boolean {
        val t = text.trim()
        if (t.length < 8 || t.length > PASTED) return false
        val cjk = t.count { it.code in 0x3040..0x9FFF || it.code in 0xAC00..0xD7A3 }
        val size = if (cjk * 3 > t.length) t.length else t.split(Regex("\\s+")).size * 2
        val points = JOINS.findAll(t).count().coerceAtMost(3) + WIDE.findAll(t).map { it.value.lowercase() }.toSet().size.coerceAtMost(3) +
            (if (LISTED.findAll(t).count() >= 2) 2 else 0) + (if (t.count { it == '、' } >= 2) 1 else 0) +
            (if (size >= 80) 2 else if (size >= 36) 1 else 0)
        return points >= 2
    }

    /** 给更聪明的模型：只拆步骤，不许编应用里长什么样。 */
    const val PLAN_INSTRUCTIONS =
        "You plan for an assistant that operates the user's Android phone: it sees the screen, taps, types, scrolls, opens apps and links, " +
            "reads notifications, handles files, photos, alarms, calendar and contacts, and can repeat a step for many items. You only plan. " +
            "Reply in the language of the request with a numbered list of 2 to 12 short steps, in order. Each step: what to do, and after it in " +
            "brackets how to tell that it is done. Work that repeats is one step that names how to know nothing is left. Say which app, but do not " +
            "invent menus, buttons or prices you are not sure of. Keep to what was asked: things nobody needs go to the trash, and no step empties the " +
            "trash, deletes for good, sends, buys or changes a setting unless the request says so. If a word in the request can mean two things, choose the likelier and say so in " +
            "one line at the end. No introduction, no closing remark."

    /** 拆好的步骤交给干活的模型。 */
    fun note(plan: String?): String =
        "This request has several parts. " +
            (if (plan.isNullOrBlank()) "First break it into steps yourself." else "A stronger model broke it down:\n<steps>\n${plan.trim().take(PLAN_CHARS)}\n</steps>\nThe user's own words win where they differ.") +
            " In your first response call update_plan with the steps, all of them, together with the first action. Then do them one by one, " +
            "update the plan as each is done, and check on the screen that a step really worked before you mark it. When a step fails, try " +
            "another way, then go on with the rest and say at the end what is left. Do not stop half way to report or to ask whether to go on; " +
            "finish only when every step is done or truly cannot be. Work that repeats goes on until nothing is left, however many times it takes."

    /** 清单上还有没开始的步骤就想收工：退回一次，写明还差什么；没有就是空。 */
    fun unfinished(plan: PlanRevision?): String? {
        val left = plan?.items.orEmpty().filter { it.status == PlanStatus.PENDING && it.text.isNotBlank() }
        if (left.isEmpty()) return null
        return "NOT FINISHED: your plan still has steps that were never started:\n" + left.joinToString("\n") { "- ${it.text}" } +
            "\nDo them now. If they are already done or no longer needed, or cannot be done, call finish again and say so."
    }

    private const val PLAN_CHARS = 4_000
}
