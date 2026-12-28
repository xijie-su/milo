package com.phoneuse.app

import android.content.Context
import com.phoneuse.i18n.cn
import com.phoneuse.mcp.callCancellable
import com.phoneuse.mcp.readCapped
import com.phoneuse.ui.theme.Secretary
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.util.concurrent.TimeUnit

/**
 * 念话用谁的声音。存成一句短话：空的 = 跟着秘书；`server:calm` = 自己服务器上的一个声音；
 * `phone:low` = 手机自带的声音压低；`phone:=名字` = 手机自带的某一个声音。
 */
sealed interface VoiceTone {
    data object Secretary : VoiceTone
    data class Server(val id: String) : VoiceTone
    data class Phone(val pitch: Float = 1f, val name: String? = null) : VoiceTone

    companion object {
        const val LOW = 0.72f
        const val MID = 0.86f
        const val HIGH = 1.25f

        fun parse(saved: String): VoiceTone = when {
            saved.startsWith("server:") && saved.length > 7 -> Server(saved.drop(7))
            saved.startsWith("phone:=") && saved.length > 7 -> Phone(name = saved.drop(7))
            saved == "phone:low" -> Phone(LOW)
            saved == "phone:mid" -> Phone(MID)
            saved == "phone:high" -> Phone(HIGH)
            saved == "phone:" -> Phone()
            else -> Secretary
        }
    }
}

/** 自己服务器上有哪些声音（OpenAI 的 audio/speech 格式），记住上次问到的，开口第一句就能用。 */
object VoiceTones {
    /** 电脑版 Speech.swift 的同一批声音、同样的叫法。 */
    private val NAMES = linkedMapOf<String, () -> String>(
        "calm" to { cn("沉稳男声") }, "deep" to { cn("低沉磁性男声") }, "warm" to { cn("温暖男声") }, "young" to { cn("年轻男声") }, "anchor" to { cn("播音男声") },
        "story" to { cn("说书大叔") }, "butler" to { cn("儒雅管家") }, "bright" to { cn("清爽女声") }, "gentle" to { cn("温柔女声") },
    )
    private const val FILE = "voice_tones"
    private val JSON = "application/json".toMediaType()
    private val LISTED = Regex("可用[：:]\\s*([A-Za-z0-9_\\-,，、 ]+)")

    private val _server = MutableStateFlow<List<String>>(emptyList())

    /** 服务器上的声音；没有就是空的。 */
    val server: StateFlow<List<String>> = _server.asStateFlow()

    /** 现在选的（[VoiceTone.parse] 的写法）。 */
    @Volatile var chosen = ""

    /** 这位秘书本来的声音，和电脑版一样；服务器上没有同名的就用第一个。 */
    fun of(who: Secretary, voices: List<String>): String? = when (who) {
        Secretary.YAOGUANG, Secretary.CLARA -> "gentle"
        Secretary.TIANXUAN, Secretary.FREYA -> "bright"
        Secretary.KAIYANG -> "calm"
        Secretary.YUHENG -> "butler"
        Secretary.OSCAR -> "deep"
        Secretary.FELIX -> "warm"
    }.takeIf { it in voices } ?: voices.firstOrNull()

    fun label(id: String): String = NAMES[id]?.invoke() ?: id

    /** 设置里、和模型说话时用的全部选择：存的字 → 叫法。[phone] 是手机自带的几个声音。 */
    fun choices(who: Secretary, voices: List<String>, phone: List<String> = emptyList()): List<Pair<String, String>> = buildList {
        val own = of(who, voices)?.let { label(it) }
        add("" to if (own == null) cn("跟着秘书") else cn("跟着秘书") + " · " + own)
        for (id in NAMES.keys.filter { it in voices } + voices.filter { it !in NAMES }) add("server:$id" to label(id))
        add("phone:low" to cn("手机自带 · 低沉"))
        add("phone:mid" to cn("手机自带 · 稍低"))
        add("phone:" to cn("手机自带 · 原声"))
        add("phone:high" to cn("手机自带 · 清亮"))
        if (phone.size > 1) phone.take(MAX_PHONE).forEachIndexed { i, name -> add("phone:=$name" to cn("手机自带") + " " + (i + 1)) }
    }

    /** 试听念的一句。 */
    fun sample(context: Context): String = cn("你好，我是{0}，以后就用这个声音跟你说话。").replace("{0}", Secretary.now(context).label)

    /** 记住的先用上。 */
    fun load(context: Context, base: String) {
        val p = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        _server.value = if (base.isNotBlank() && p.getString("base", null) == base) p.getString("voices", "").orEmpty().split(',').filter { it.isNotBlank() } else emptyList()
    }

    /** 去服务器问一遍有哪些声音。问不到（断网）就留着记住的；服务器说没有这个功能才清掉。 */
    suspend fun refresh(context: Context, http: OkHttpClient, base: String, key: String) {
        load(context, base)
        val url = speechAddress(base) ?: return
        val quick = http.newBuilder().callTimeout(6, TimeUnit.SECONDS).build()
        val found = try {
            ask(quick, url, key)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return
        }
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit().putString("base", base).putString("voices", found.joinToString(",")).apply()
        _server.value = found
    }

    /** `audio/voices` 是很多自建服务的习惯；没有的，故意报一个没有的名字，让它把有的列出来。 */
    private suspend fun ask(http: OkHttpClient, url: HttpUrl, key: String): List<String> {
        fun request(to: HttpUrl) = Request.Builder().url(to).apply { if (key.isNotBlank()) header("Authorization", "Bearer $key") }
        val listed = http.callCancellable(request(url.resolve("voices")!!).build()) { r, _ -> if (r.isSuccessful) fromList(r.readCapped(100_000)) else emptyList() }
        if (listed.isNotEmpty()) return listed
        val wrong = buildJsonObject { put("model", "tts-1"); put("input", "."); put("voice", "?") }.toString().toRequestBody(JSON)
        return http.callCancellable(request(url).post(wrong).build()) { r, _ ->
            if (r.code in 500..599) throw java.io.IOException("busy")
            if (r.code == 400 || r.code == 422) fromError(r.readCapped(100_000)) else emptyList()
        }
    }

    internal fun fromList(body: String): List<String> = runCatching {
        val root = Json.parseToJsonElement(body)
        val rows = root as? JsonArray ?: (root as? JsonObject)?.let { it["voices"] ?: it["data"] } as? JsonArray ?: return emptyList()
        rows.mapNotNull { v -> ((v as? JsonPrimitive) ?: (v as? JsonObject)?.let { it["id"] ?: it["name"] } as? JsonPrimitive)?.contentOrNull }.let(::clean)
    }.getOrDefault(emptyList())

    internal fun fromError(body: String): List<String> = LISTED.find(body)?.groupValues?.get(1)?.split(',', '，', '、').orEmpty().let(::clean)

    private fun clean(names: List<String>) = names.map { it.trim() }.filter { it.matches(Regex("[A-Za-z0-9_\\-.]{1,40}")) }.distinct().take(MAX_SERVER)

    /** 只发给用户自己的服务器：https，或者就在这台手机上。 */
    fun speechAddress(base: String): HttpUrl? = base.toHttpUrlOrNull()?.takeIf { it.isHttps || it.host in CompatibleEndpoints.CLEARTEXT_HOSTS }?.resolve("audio/speech")

    // ---- 用嘴换：“换个声音”“换成年轻男声”“你有几个声音”（和电脑版同一张词表）

    /** 说的是它自己的声音，不是音量，也不是给视频配音。 */
    private val ABOUT = Regex(
        "(?:换|改|用|变|切).{0,6}(?:声音|音色|嗓音|嗓子|男声|女声)|(?:声音|音色|嗓音).{0,4}(?:换|改|变)|(?:你|米洛).{0,4}(?:有|会).{0,4}(?:几|哪|多少).{0,4}(?:声音|音色|嗓音)|" +
            "(?:change|switch|use).{0,20}voice|how many voices|what voices|声を(?:変|か)え|(?:목소리|음성).{0,6}바꿔",
        RegexOption.IGNORE_CASE,
    )
    private val NOT_ABOUT = Regex("音量|大声|小声|铃声|铃音|配音|视频|录音|变声|唱|歌|音乐|耳机|蓝牙|音箱|通话|微信|文件|打开|关掉|关闭|volume|ringtone|video", RegexOption.IGNORE_CASE)
    private val WORDS = listOf(
        "calm" to "沉稳|稳重|calm|落ち着|차분", "deep" to "低沉|磁性|低音|deep|低い|낮은", "warm" to "温暖|温和|亲切|warm|温か|あたたか|따뜻",
        "young" to "年轻|小伙|阳光|young|若い|젊은", "anchor" to "播音|新闻|主播|主持|news|announcer|アナウンサー|아나운서",
        "story" to "说书|大叔|沙哑|讲故事|story|語り|이야기", "butler" to "管家|儒雅|斯文|butler|執事|집사",
        "bright" to "清爽|清亮|bright|明るい|밝은", "gentle" to "温柔|柔和|gentle|soft|やさしい|부드러",
    ).map { (id, words) -> id to Regex(words, RegexOption.IGNORE_CASE) }
    private val WOMEN = setOf("bright", "gentle")
    private val ASKS = Regex("几个|几种|哪些|哪几|多少|how many|which|what voices|いくつ|몇|어떤", RegexOption.IGNORE_CASE)
    private val WOMAN = Regex("女|여자|여성|woman|female", RegexOption.IGNORE_CASE)
    private val MAN = Regex("男|남자|남성|\\bman\\b|\\bmale\\b", RegexOption.IGNORE_CASE)
    private val BUILT_IN = Regex("手机自带|系统(?:的)?声音|自带的?声音|原声|phone's own|built-in", RegexOption.IGNORE_CASE)
    private val WITH_IT = Regex("跟着秘书|默认(?:的)?声音|原来的声音|default voice", RegexOption.IGNORE_CASE)

    /** 要换成的声音（只是问有哪些就是空）和回话；说的不是这回事就是 null。[now] 是现在存着的那句。 */
    fun asked(text: String, now: String, who: Secretary, voices: List<String>): Pair<String?, String>? {
        if (text.length > 30 || !ABOUT.containsMatchIn(text) || NOT_ABOUT.containsMatchIn(text)) return null
        val all = choices(who, voices)
        fun pick(saved: String): Pair<String?, String> = saved to cn("好，换成{0}了，你听听怎么样？").replace("{0}", all.first { it.first == saved }.second)
        if (ASKS.containsMatchIn(text)) return null to cn("我有这些声音：{0}。想换就说，换成哪一个。").replace("{0}", all.drop(1).joinToString("、") { it.second })
        if (WITH_IT.containsMatchIn(text)) return pick("")
        val known = NAMES.keys.filter { it in voices }
        if (BUILT_IN.containsMatchIn(text) || known.isEmpty()) return when {
            Regex("低沉|低一|男|deep|low", RegexOption.IGNORE_CASE).containsMatchIn(text) -> pick("phone:low")
            Regex("清亮|高一|尖|bright|high", RegexOption.IGNORE_CASE).containsMatchIn(text) -> pick("phone:high")
            BUILT_IN.containsMatchIn(text) -> pick("phone:")
            else -> listOf("phone:low", "phone:mid", "phone:", "phone:high").let { l -> pick(l[(l.indexOf(now) + 1) % l.size]) }
        }
        WORDS.firstOrNull { (id, words) -> id in known && words.containsMatchIn(text) }?.let { return pick("server:" + it.first) }
        // 没点名：换下一个；说了男声、女声就在那几个里换。
        val ids = if (WOMAN.containsMatchIn(text)) known.filter { it in WOMEN } else if (MAN.containsMatchIn(text)) known.filter { it !in WOMEN } else known
        val from = (VoiceTone.parse(now) as? VoiceTone.Server)?.id ?: of(who, voices)
        return pick("server:" + ids.ifEmpty { known }.let { l -> l[(l.indexOf(from) + 1) % l.size] })
    }

    private const val MAX_SERVER = 40
    private const val MAX_PHONE = 8
}
