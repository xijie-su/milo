package com.phoneuse.usage

import android.content.Context
import com.phoneuse.BuildConfig
import com.phoneuse.app.AppGraph
import com.phoneuse.i18n.Lang
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.LocalDate
import java.time.ZoneOffset

/**
 * How many people use Milo each day. On a day the app is used it says so once, with three things and nothing else: the kind of
 * device ("android"), the app's version and its language. No id of any kind, so two days cannot be linked to one person, and the
 * server (server/ in the repository) only adds one to that day's number. Off in Settings › Privacy and data; never in debug builds.
 */
object DailyCount {
    internal const val FILE = "daily_count"
    private const val DAY = "day"
    private val one = Mutex()

    /** What is sent. */
    fun body(version: String, language: String): String = """{"p":"android","v":"${MiloServer.version(version)}","l":"$language"}"""

    /** The day to remember as told, or null when nothing was sent and it should be tried again. */
    internal suspend fun tell(today: String, told: String?, on: Boolean, send: suspend () -> Boolean): String? =
        if (!on || told == today || !send()) null else today

    /** The app is in use: called whenever it opens or a task starts; does nothing after the first time each day. */
    suspend fun used(context: Context) {
        if (BuildConfig.DEBUG) return
        val kept = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        one.withLock {
            val today = LocalDate.now(ZoneOffset.UTC).toString()
            tell(today, kept.getString(DAY, null), AppGraph.settings.dailyCount.first()) { MiloServer.post(MiloServer.used(), body(BuildConfig.VERSION_NAME, Lang.code)) in 200..299 }
                ?.let { kept.edit().putString(DAY, it).apply() }
        }
    }
}
