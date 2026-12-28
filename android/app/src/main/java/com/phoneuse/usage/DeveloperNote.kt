package com.phoneuse.usage

import android.content.Context
import com.phoneuse.BuildConfig
import com.phoneuse.app.AppGraph
import com.phoneuse.i18n.Lang
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.time.LocalDate
import java.util.TimeZone

/**
 * Milo's own two servers: people in mainland China reach the one in Beijing, everybody else the one in Tokyo. Which one is told by
 * the time zone of the phone, so nothing has to be looked up. Both run server/ in the repository.
 */
internal object MiloServer {
    private val CHINA = setOf("Asia/Shanghai", "Asia/Urumqi", "Asia/Chongqing", "Asia/Chungking", "Asia/Harbin", "Asia/Kashgar", "PRC")

    fun used(zone: String = TimeZone.getDefault().id): String = if (zone in CHINA) "https://81.70.243.47/milo/v1/used" else "https://milo.43-165-166-145.sslip.io/v1/used"
    fun note(zone: String = TimeZone.getDefault().id): String = if (zone in CHINA) "https://81.70.243.47/milo/v1/note" else "https://milo-note.43-165-166-145.sslip.io/v1/note"

    fun version(name: String): String = name.takeWhile { it.isDigit() || it == '.' }.trimEnd('.')

    /** The answer's status, null when there was none. */
    suspend fun post(url: String, body: String): Int? = withContext(Dispatchers.IO) {
        runCatching {
            // Nothing that tells phones apart, the library's own name included.
            val request = Request.Builder().url(url).header("User-Agent", "Milo").post(body.toRequestBody("application/json".toMediaType())).build()
            AppGraph.http.newCall(request).execute().use { it.code }
        }.getOrNull()
    }
}

/**
 * A note to the developer, written in Settings › About. It goes straight to the project's server with the three words of [DailyCount]
 * and, if the writer wants an answer, a way to reach them. One a day.
 */
object DeveloperNote {
    enum class Result { SENT, TOO_MANY, FAILED }

    const val LONGEST = 500
    const val LONGEST_CONTACT = 100
    private const val DAY = "note_day"

    fun length(text: String): Int = text.codePointCount(0, text.length)

    /** No more letters than allowed, and never half an emoji. */
    fun cut(text: String, most: Int): String = if (length(text) <= most) text else text.substring(0, text.offsetByCodePoints(0, most))

    fun body(text: String, contact: String, version: String, language: String): String = JsonObject(
        linkedMapOf("p" to "android", "v" to MiloServer.version(version), "l" to language, "t" to text.trim(), "c" to contact.trim()).mapValues { JsonPrimitive(it.value) },
    ).toString()

    /** What the answer means; [today] is remembered only for a note that arrived. */
    internal suspend fun send(today: String, sent: String?, keep: (String) -> Unit, post: suspend () -> Int?): Result {
        if (sent == today) return Result.TOO_MANY
        return when (post() ?: 0) {
            in 200..299 -> Result.SENT.also { keep(today) }
            429 -> Result.TOO_MANY
            else -> Result.FAILED
        }
    }

    suspend fun send(context: Context, text: String, contact: String): Result {
        val kept = context.getSharedPreferences(DailyCount.FILE, Context.MODE_PRIVATE)
        return send(LocalDate.now().toString(), kept.getString(DAY, null), { kept.edit().putString(DAY, it).apply() }) {
            MiloServer.post(MiloServer.note(), body(text, contact, BuildConfig.VERSION_NAME, Lang.code))
        }
    }
}
