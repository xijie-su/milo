package com.phoneuse.helper

import com.phoneuse.i18n.Lang

/**
 * What people say to the assistant itself, in one language: its name, stop, rest, close, the orders of the learning mode, yes and no.
 * Chinese is written out as patterns; the other languages are lists of words that [words] turns into the same patterns.
 */
internal class VoiceWords(
    /** The name at the start, with an optional greeting before it. */
    val name: Regex,
    /** Only the greeting: the name it has now comes after it ([CalledName]). */
    val hello: Regex,
    /** Sounds that are not words. */
    val hums: Regex,
    /** Politeness at either end of an order, taken off before it is compared. */
    val soft: Regex,
    val stops: Set<String>,
    val rests: Set<String>,
    val closes: Set<String>,
    /** What Whisper writes for silence and noise. */
    val invented: Regex,
    /** A correction or an addition while it works. */
    val interjects: Regex,
    /** Enough of a sentence to know it is a stop. */
    val surelyStop: Regex,
    val likeStop: Regex,
    /** "Learning mode: …"; the first group, or else what follows, is the topic. */
    val teach: Regex,
    val topicEdges: Regex,
    val taught: Regex,
    val untaught: Regex,
    val fixes: Regex,
    val yes: Regex,
    val no: Regex,
    /** Letters a correction may have. */
    val short: Int = 60,
    /** Letters read aloud. */
    val aloud: Int = 200,
    val joint: String = ". ",
) {
    companion object {
        private val NEVER = Regex("(?!)")

        /** The words of the app's language. */
        val now: VoiceWords get() = of(Lang.code)

        fun of(code: String): VoiceWords = when (code) {
            "zh" -> ZH; "ja" -> JA; "ko" -> KO; "es" -> ES; "fr" -> FR; "de" -> DE; "ru" -> RU; "ar" -> AR
            else -> EN
        }

        private fun list(words: String) = words.split('|').map { it.trim() }.filter { it.isNotEmpty() }

        /** [spaced]: words are set apart by spaces, so "Milo" is not the start of "Milos". */
        private fun words(
            hello: String, name: String, hums: String, before: String, after: String, stops: String, rests: String, closes: String, invented: String,
            interjects: String, surely: String, teach: String, topicEdges: String, taught: String, untaught: String, fixes: String, yes: String, no: String,
            spaced: Boolean = true,
        ): VoiceWords {
            val end = if (spaced) "(?![\\p{L}\\p{M}])" else ""
            val gap = if (spaced) "[\\s\\p{P}\\p{S}]+" else "[\\s\\p{P}\\p{S}]*"
            fun re(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE)
            val names = "(?:$name)"
            return VoiceWords(
                name = re("^(?:(?:$hello)$end[\\s\\p{P}\\p{S}]*)?(?:$names$end[\\s\\p{P}\\p{S}]*){1,3}"),
                hello = re("^[\\s\\p{P}\\p{S}]*(?:$hello)$end[\\s\\p{P}\\p{S}]*"),
                hums = re("^(?:(?:$hums)[\\s\\p{P}\\p{S}]*)+$"),
                soft = re("^(?:(?:$before)$end$gap)+(?=.)|(?:$gap(?:$after))+$"),
                stops = list(stops).toSet(),
                rests = list(rests).toSet(),
                closes = list(closes).flatMap { close -> if ("@" in close) (listOf("milo") + list(name).filter { n -> n.all { it.isLetter() } }).map { close.replace("@", it) } else listOf(close) }.toSet(),
                invented = re(invented),
                interjects = re("^(?:$interjects)$end"),
                surelyStop = re("^(?:$surely)$end"),
                likeStop = NEVER,
                teach = re(teach),
                topicEdges = re("^(?:(?:$topicEdges)$end[\\s\\p{P}]*|[\\s\\p{P}]+)+|[\\s\\p{P}]+$"),
                taught = re("^(?:$taught)$"),
                untaught = re("^(?:$names[\\s\\p{P}]*)?(?:$untaught)$"),
                fixes = re("^(?:$fixes)$end"),
                yes = re("^(?:$yes)(?:$gap(?:$yes))*$"),
                no = re("^(?:$no)(?:$gap\\S+){0,3}$"),
                short = if (spaced) 60 else 30,
                aloud = if (spaced) 200 else 90,
                joint = if (spaced) ". " else "、",
            )
        }

        private val ZH = VoiceWords(
            /*
             * “米洛”，以及识别时写成的同音字；前面可以带“嘿”“你好”。只认开头。
             * 以前的名字“小飞”照样认。不收“迷路”“米诺”“消费”“小费”：那是日常词。（与电脑版 Freefall 相同）
             */
            name = Regex("""^(?:(?:嗯|嘿|黑|嗨|喂|飞|哎|诶|欸|你好|hey|hi)[\s\p{P}\p{S}]*)?(?:(?:[小晓筱肖孝萧笑][飞菲非妃霏飛啡]|[米迷蜜密弥咪觅][洛罗萝落络骆咯裸羅蘿絡駱]|milo|mylo)[\s\p{P}\p{S}]*){1,3}""", RegexOption.IGNORE_CASE),
            hello = Regex("^[\\s\\p{P}\\p{S}]*(?:嗯|嘿|黑|嗨|喂|飞|哎|诶|欸|你好|(?:hey|hi|hello)(?![a-z]))[\\s\\p{P}\\p{S}]*", RegexOption.IGNORE_CASE),
            hums = Regex("[嗯啊哦哎呃额唉哈呵嘿嘻噢喔呀咦\\s\\p{P}\\p{S}]*"),
            soft = Regex("""^(?:好了|好|行了|行|那|你|先|快|赶紧|请|哎|诶|嗯)+(?=.)|(?:吧|啊|了|呀|啦|哦|嘛)+$"""),
            stops = setOf(
                "停", "停下", "停下来", "停一下", "停停", "停停停", "停止", "暂停", "打住", "住手", "别动", "别弄", "别做", "别搞", "别点", "别说", "别念",
                "不用", "不用做", "不用弄", "不要做", "不要弄", "不弄", "不做", "算", "算了算", "取消", "取消任务", "停止任务", "闭嘴", "stop",
            ),
            rests = setOf("退下", "休息", "休息一下", "歇着", "歇会", "歇会儿", "睡觉", "再见", "拜拜", "没事", "没事儿", "没你事", "不用你"),
            closes = setOf("关闭助理", "退出助理", "关掉助理", "关闭语音助理", "退出语音助理", "关掉语音助理", "关闭米洛", "退出米洛", "关掉米洛", "关闭米罗", "退出米罗", "关掉米罗", "关闭小飞", "退出小飞", "关掉小飞"),
            // Whisper 对着杂音编出来的话，以及它把提示词念回来。
            invented = Regex("""请不吝|明镜与点点|字幕(?:由|by|志愿者|制作|组)|謝謝(?:觀看|大家)|谢谢(?:观看|收看|大家(?:观看|收看))|感谢(?:观看|收看)|下期再见|普通话的句子|简体中文书写|^(?:thank you|bye|you)$""", RegexOption.IGNORE_CASE),
            interjects = Regex("^(?:不对|不是|错了|错啦|不要|别|改|换|再|先|还有|顺便|等等|等一下|另外|点|打开|关掉|关闭|返回|回到|往上|往下|搜|选|第[一二三四五六七八九十0-9]|用|把|帮我|给我|我说的是|我要|继续)"),
            // “取消”不算：后面可能是“明天的闹钟”。
            surelyStop = Regex("^停(?:下|一下|停|手)"),
            likeStop = Regex("^(?:[停听挺亭庭婷廷秦请][下夏吓](?:来|了)?|[停听挺]一下)$"),
            teach = Regex("^(?:来|现在|那|你|请|我们|咱们|先)*(?:(?:打开|开启|开始|进入|启动|开)?一?下?(?:学习|教学)模式|我(?:来|要|想)?教你|看(?:着|好)?我(?:怎么|做|操作|弄|玩|点)|跟(?:着)?我学)"),
            topicEdges = Regex("^(?:我(?:来|要|想)?教你|你|一下|一遍|一次|怎么|如何|做|操作|弄|吧|啊|了|，|,|。|：|:|\\s)+|(?:吧|啊|了|。|\\s)+$"),
            taught = Regex("^(?:好了?|行了?|嗯|那|我)*[，,\\s]*(?:教完|学完|做完|弄完|演示完|示范完|操作完|搞定)(?:了|啦|吧)*$|^(?:结束|退出|关闭|关掉|停止|完成)(?:学习|教学)(?:模式)?(?:了|吧)*$|^(?:你)?(?:学会|记住|看懂|看明白)了?(?:吗|没|没有|吧)*$|^就(?:是)?(?:这样|这么做)(?:了|的|吧)*$"),
            untaught = Regex("^(?:.{0,3}(?:飞|[米迷蜜密弥咪觅][洛罗萝落络骆咯裸羅蘿絡駱]|milo|mylo)[，,\\s]*)?(?:那|还是)?(?:算了|取消|取消学习|不教|不学|别学|别记|不用学|不用记)(?:了|吧|啦)*$"),
            fixes = Regex("^(?:不对|错了|不是|改|你?漏|还有|还要|少了|多了|应该|最后|开头|中间|注意|记得|第.{1,3}步)"),
            yes = Regex("""^(?:好的?|可以|行|对的?|是的?|嗯|确认|确定|没问题|同意)?[，,\s]*(?:发送?|发吧|发送吧|发出去吧?|确认发送|可以发送?|确认|确定|可以|好的?|行)[吧了啊]?$"""),
            no = Regex("""^(?:不|别|先不|不要|取消|算了|不发|别发|不行|不用|先别).{0,4}$"""),
            short = 30,
            aloud = 90,
            joint = "，",
        )

        private val EN = words(
            hello = "hey|hi|hello|ok|okay|yo", name = "milo|mylo|mielo|meelo|my low",
            hums = "uh+|um+|hmm*|mm+|mhm|ah+|oh+|er+|huh|ha(?:ha)*|eh",
            before = "ok|okay|please|now|just|well|so|all right|alright|and", after = "please|now|thanks|thank you|ok|okay",
            stops = "stop|stop it|stop that|stop now|stop there|stop working|stop talking|stop reading|pause|hold on|enough|that's enough|cancel|cancel it|cancel that|cancel the task|stop the task|forget it|never mind|nevermind|don't|don't do it|don't do that|shut up|be quiet|quiet|abort",
            rests = "goodbye|bye|bye bye|that's all|that is all|nothing|it's nothing|take a break|rest|go to sleep|sleep|you can go|dismissed|see you",
            closes = "close @|quit @|exit @|turn off @|close the assistant|quit the assistant|exit the assistant|turn off the assistant|close the voice assistant|turn off the voice assistant",
            invented = "thanks for watching|thank you for watching|please subscribe|like and subscribe|subtitles by|captions by|amara\\.org|see you (?:in the )?next (?:video|time)|^(?:thank you|you|bye)$",
            interjects = "no|not|wrong|that's wrong|don't|change|make it|use|also|and|then|next|first|wait|instead|actually|tap|press|open|close|go back|back|scroll|up|down|left|right|search|pick|choose|select|the (?:first|second|third|fourth|last|other|next)|i meant|i mean|i want|give me|help me|continue|keep going|again|try",
            surely = "stop (?:it|that|now|there|right there|working|talking|reading)",
            teach = "^(?:(?:let's|let us|please|now|ok|okay|start|enter|open|begin|go into|go to|turn on|switch to)\\s+)*(?:the\\s+)?(?:learning|teaching|teach|learn) mode|^(?:now\\s+)?(?:let me|i'll|i will|i want to|i'm going to|i'm gonna)\\s+(?:teach|show) you|^watch (?:me|how i)|^learn from me",
            topicEdges = "how to|how i|to|do|doing|this|now|please|once",
            taught = "(?:(?:ok|okay|all right|alright|so|and|that's it|right)[\\s,.]*)*(?:(?:i'm|i am|we're|it's|all)\\s+)?(?:done|finished)(?:\\s+(?:teaching|now))?|(?:(?:ok|okay|all right|alright|so|and|right)[\\s,.]*)+that's (?:it|all)|(?:end|stop|exit|finish|leave|close|quit) (?:the )?(?:learning|teaching)(?: mode)?|(?:did you )?g[eo]t it|that's (?:it|all|how (?:you|to|i) do it|how it's done)",
            untaught = "never ?mind|forget it|cancel(?: it| that| learning)?|don't (?:learn|save|remember) (?:it|this|that)|don't bother|scrap (?:it|that)",
            fixes = "no|wrong|not|that's not|you (?:missed|forgot|skipped|left out)|actually|also|should|it should|you should|there's|missing|the (?:last|first|second|third|fourth|next)|step|remember|note|at the (?:end|start|beginning)|in the middle|change|instead|before|after|don't",
            yes = "yes|yeah|yep|yup|sure|ok|okay|go ahead|send|send it|do it|confirm|confirmed|please|please do|fine|that's fine|correct|right|sounds good",
            no = "no|nope|don't|do not|cancel|stop|not yet|wait|never mind|not now",
        )

        private val JA = words(
            hello = "ねえ|ねぇ|ヘイ|へい|ハイ|はい|おい|こんにちは|やあ|hey|hi", name = "ミロ|みろ|見ろ|ミーロ|マイロ|ミロー|milo|mylo",
            hums = "[あうえおん]+[ーっ]*|うーん|えーと|えっと|ええ|まあ|は[はっ]*|ふ[ふーん]*|へ[えー]*|ほ[うお]*",
            before = "もう|じゃあ|じゃ|ちょっと|まず|今|とりあえず|はい|うん|お願い", after = "ください|下さい|よ|ね|な|お願い|お願いします",
            stops = "止まって|止まれ|止めて|とめて|やめて|やめろ|やめ|ストップ|停止|停止して|中止|中止して|キャンセル|キャンセルして|取り消し|待って|ちょっと待って|待った|もういい|もういいよ|いいや|しなくていい|黙って|静かに|静かにして|一時停止|stop",
            rests = "おやすみ|おやすみなさい|休んで|休んでて|さようなら|さよなら|バイバイ|またね|じゃあね|何でもない|なんでもない|大丈夫|以上|下がって",
            closes = "@を閉じて|@を終了|@を終了して|@を切って|@を消して|アシスタントを閉じて|アシスタントを終了|アシスタントを終了して|アシスタントを切って|音声アシスタントを終了して",
            invented = "ご視聴ありがとう|ご覧いただきありがとう|チャンネル登録|高評価|字幕(?:by|作成|製作)|次の動画で|また次回|最後までご視聴|^(?:ありがとうございました|thank you|you|bye)$",
            interjects = "違う|ちがう|違います|そうじゃ|じゃなくて|いや|やっぱり|変えて|もう一度|もっと|あと|それと|それから|ついでに|先に|まず|次|戻って|戻る|上|下|左|右|押して|タップ|開いて|閉じて|検索|選んで|[一二三四五六七八九十0-9]+(?:番|つ目|個目)|最後|それを|これを|続けて|欲しい|ほしい",
            surely = "止まって|止まれ|止めて|とめて|やめて|やめろ|ストップ",
            teach = "^(?:では|じゃあ|今から|これから)?\\s*(?:学習|ティーチ|教育|お手本)モード|^(.*?)(?:の?やり方を|の?方法を|を)?(?:教える|教えます)(?:ね|よ|から|からね)*$|^(?:今から|これから)?(?:私|僕|俺)?(?:が|の)?(?:やる|する|操作する)?(?:の|ところ)?を?見て(?:て|いて|おいて)?(?:ね|よ)?$|^お手本を見せる(?:ね|よ)?",
            topicEdges = "を?(?:始めて|開始|オン)|で|に|して|、|：",
            taught = "(?:はい|よし|これで|うん|じゃあ)?[、\\s]*(?:終わり|終わった|おわり|おわった|完了|できた|以上|終了)(?:です|だ|よ|ました|ね)*|(?:学習|教育)(?:モード)?を?(?:終了|終わり|終わって|やめて|止めて)(?:して)?|(?:覚えた|わかった|分かった)(?:かな|か|の)?|こう(?:やる|する|やって)(?:んだ|の|だけ)?(?:よ|ね)?",
            untaught = "やっぱり(?:いい|やめる|やめて|やめ)|やめて|やめる|やめ|キャンセル(?:して)?|中止(?:して)?|覚えなくていい(?:よ)?|もういい(?:よ)?|なし(?:で)?",
            fixes = "違う|ちがう|違います|間違|じゃなくて|そうじゃ|抜けて|足りない|多い|最後|最初|途中|注意|必ず|覚えて|[一二三四五六七八九十0-9]+(?:番|つ目|番目)|あと|それと|本当は|正しくは|直して|変えて",
            yes = "はい|うん|ええ|いいよ|いいです|オーケー|オッケー|ok|送って|送信|送信して|どうぞ|お願い|お願いします|確認|大丈夫|それで|それでいい|了解",
            no = "いいえ|いや|ううん|だめ|ダメ|駄目|やめて|やめ|キャンセル|送らないで|待って|まだ|違う|しないで",
            spaced = false,
        )

        private val KO = words(
            hello = "야|헤이|안녕|저기|하이|hey|hi", name = "밀로야|마일로야|미로야|밀로|마일로|밀러|미로|milo|mylo",
            hums = "[음응어아흠에오으]+|하+|헤+|호+|흐+",
            before = "이제|자|그럼|좀|일단|지금|그냥|아니|야", after = "줘|줘요|주세요|좀|이제|요|제발",
            stops = "멈춰|멈춰줘|멈춰 줘|멈춰라|정지|스톱|스탑|그만|그만해|그만해줘|그만해 줘|그만둬|중지|중지해|중단|중단해|취소|취소해|취소해줘|취소해 줘|잠깐|잠깐만|기다려|됐어|됐어요|됐다|하지 마|하지마|안 해도 돼|조용히|조용히 해|일시정지|stop",
            rests = "쉬어|쉬고 있어|쉬어도 돼|잘 자|잘자|잘 가|안녕히 가세요|바이|바이바이|아무것도 아니야|괜찮아|이제 됐어|들어가",
            closes = "@ 꺼|@ 꺼줘|@ 꺼 줘|@ 종료|@ 종료해|@ 닫아|@ 닫아줘|비서 꺼|비서 꺼줘|비서 종료|음성 비서 꺼|음성 비서 꺼줘|음성 비서 종료",
            invented = "시청해 ?주셔서 감사|구독과? ?좋아요|구독 부탁|자막 (?:제공|by)|mbc 뉴스|다음 (?:영상|시간)에서? (?:만나|뵙)|한글자막|^(?:감사합니다|thank you|you|bye)$",
            interjects = "아니|아니야|아니요|틀렸|그게 아니|말고|바꿔|다시|더|먼저|그리고|또|추가로|잠깐|눌러|탭|열어|닫아|돌아가|뒤로|위로|아래로|왼쪽|오른쪽|검색|골라|선택|[0-9]+번|첫 ?번째|두 ?번째|세 ?번째|마지막|계속|내 말은|그거",
            surely = "멈춰|그만|스톱|스탑|중지해|중단해",
            teach = "^(?:이제|자|지금)?\\s*(?:학습|교육|가르치기) ?모드|^(.*?)\\s*(?:(?:하는|쓰는)? ?(?:법|방법)을?)?\\s*(?:가르쳐|알려) ?(?:줄게|줄게요|드릴게요)$|^(?:내가|제가) (?:하는|어떻게) .{0,8}(?:봐|보세요|잘 봐)|^(?:나|날) 따라 ?해",
            topicEdges = "을|를|으로|로|시작|켜줘|켜 줘|켜",
            taught = "(?:자|이제|응|네|됐어)?[,\\s]*(?:다 ?했어|끝났어|끝|끝이야|완료|다 됐어|다 가르쳤어)(?:요)?|(?:학습|교육)(?: ?모드)? ?(?:종료|끝|꺼|그만|끝내)(?:줘|해)?|(?:알겠어|배웠어|기억했어)(?:요)?|이렇게 하면 돼(?:요)?",
            untaught = "취소(?:해|해줘)?|됐어|그만둬|관두자|배우지 마|기억하지 마|저장하지 마|안 ?가르칠래|없던 걸로 해",
            fixes = "아니|틀렸|그게 아니|말고|빠졌|빠뜨렸|빼먹|그리고|또|마지막|처음|중간|주의|꼭|기억해|[0-9]+(?:번|단계)|첫 ?번째|두 ?번째|세 ?번째|사실은|고쳐|바꿔|해야",
            yes = "네|예|응|어|그래|좋아|좋아요|오케이|ok|보내|보내줘|보내 줘|확인|괜찮아|해줘|해 줘|맞아|진행해",
            no = "아니|아니요|아니야|안 돼|안돼|하지 마|하지마|취소|보내지 마|보내지마|잠깐|아직|됐어",
            spaced = false,
        )

        private val ES = words(
            hello = "hola|oye|eh|hey|ey|ok", name = "milo|mylo|mailo|miló",
            hums = "eh+|em+|mm+|hmm*|ah+|oh+|uh+|ja(?:ja)*|ay",
            before = "vale|bueno|venga|por favor|ahora|ya|pues|ok|oye|y", after = "por favor|ya|ahora|gracias|vale",
            stops = "para|para ya|páralo|paralo|parar|detente|alto|basta|basta ya|ya basta|cancela|cancélalo|cancelalo|cancelar|cancela la tarea|espera|espera un momento|déjalo|dejalo|olvídalo|olvidalo|no lo hagas|no hagas nada|cállate|callate|silencio|pausa|stop",
            rests = "adiós|adios|hasta luego|descansa|nada|no es nada|eso es todo|ya está|ya esta|puedes irte|a dormir|duerme|chao|buenas noches",
            closes = "cierra @|cerrar @|apaga @|salir de @|cierra el asistente|apaga el asistente|cierra el asistente de voz|apaga el asistente de voz",
            invented = "gracias por ver|suscríbete|suscribete|subtítulos|subtitulado por|amara\\.org|hasta el próximo vídeo|nos vemos en el próximo|^(?:gracias|thank you|you|bye)$",
            interjects = "no|mal|eso no|está mal|cambia|cámbialo|mejor|también|además|y|luego|después|primero|espera|toca|pulsa|abre|cierra|vuelve|atrás|sube|baja|arriba|abajo|izquierda|derecha|busca|elige|selecciona|el (?:primero|segundo|tercero|último|otro)|la (?:primera|segunda|tercera|última|otra)|quiero|quería decir|quise decir|dame|ayúdame|sigue|continúa|otra vez|usa|pon",
            surely = "para ya|páralo|paralo|detente|basta",
            teach = "^(?:(?:vamos a|activa|activar|empieza|inicia|entra en|abre|pon|ahora)\\s+)*(?:el\\s+)?modo (?:de )?(?:aprendizaje|enseñanza|aprender)|^(?:ahora\\s+)?(?:te voy a|voy a|te|déjame)\\s+(?:enseñar(?:te)?|enseño|mostrar(?:te)?|muestro)|^(?:mira|fíjate|observa) cómo|^aprende de mí",
            topicEdges = "a|cómo|como|se|hacer|hago|esto|ahora|por favor",
            taught = "(?:(?:vale|bueno|ya|y|ok|listo)[\\s,.]*)*(?:he terminado|ya está|ya esta|terminado|terminé|termine|listo|hecho|acabé|he acabado)|(?:termina|terminar|sal del|salir del|cierra el|fin del) (?:modo )?(?:de )?(?:aprendizaje|enseñanza)|(?:lo )?(?:has )?(?:entendido|aprendido|pillado)|así se hace|eso es todo",
            untaught = "déjalo|dejalo|olvídalo|olvidalo|cancela(?:lo)?|cancélalo|no lo (?:aprendas|guardes|recuerdes)|no importa|da igual",
            fixes = "no|mal|está mal|eso no|te (?:falta|faltó|has saltado|saltaste)|falta|sobra|también|además|debe|debería|tiene que|hay que|el (?:último|primero|segundo|tercer) paso|la última|al (?:final|principio)|en medio|recuerda|ojo|cuidado|paso|cambia|en realidad|antes|después",
            yes = "sí|si|claro|vale|ok|de acuerdo|adelante|envía|envíalo|envíala|envialo|envíaselo|mándalo|mandalo|hazlo|confirma|confirmo|confirmado|correcto|está bien|por favor|bien",
            no = "no|cancela|cancelar|para|todavía no|aún no|espera|déjalo|mejor no",
        )

        private val FR = words(
            hello = "hé|hey|eh|salut|bonjour|ok|dis|coucou", name = "milo|mylo|milot|millot|mailo",
            hums = "euh+|heu+|hum+|hmm*|mm+|ah+|oh+|ben|ha(?:ha)*|hein",
            before = "ok|bon|bien|allez|maintenant|s'il te plaît|s'il vous plaît|alors|non|et|d'accord", after = "s'il te plaît|s'il vous plaît|maintenant|merci|là|tout de suite",
            stops = "stop|arrête|arrête-toi|arrêtez|arrête ça|arrête tout|arrête de parler|pause|attends|attends un peu|une minute|ça suffit|assez|annule|annule ça|annule tout|annuler|annule la tâche|laisse tomber|laisse|oublie|oublie ça|ne fais rien|ne fais pas ça|tais-toi|chut|silence|c'est bon",
            rests = "au revoir|à plus|à plus tard|salut|bonne nuit|repose-toi|rien|c'est rien|ce n'est rien|c'est tout|tu peux partir|dors|ciao",
            closes = "ferme @|fermer @|quitte @|éteins @|désactive @|ferme l'assistant|éteins l'assistant|quitte l'assistant|ferme l'assistant vocal|éteins l'assistant vocal",
            invented = "merci d'avoir regardé|abonnez-vous|sous-titr|amara\\.org|à la prochaine vidéo|n'oubliez pas de vous abonner|^(?:merci|merci\\.|thank you|you|bye)$",
            interjects = "non|pas|c'est faux|ce n'est pas|change|plutôt|aussi|et|puis|ensuite|d'abord|attends|appuie|touche|clique|ouvre|ferme|reviens|retour|monte|descends|en haut|en bas|à gauche|à droite|cherche|choisis|sélectionne|le (?:premier|deuxième|troisième|dernier|suivant)|la (?:première|deuxième|troisième|dernière|suivante)|je veux|je voulais dire|donne-moi|aide-moi|continue|encore|utilise|mets",
            surely = "arrête-toi|arrête ça|arrête tout|ça suffit|stop",
            teach = "^(?:(?:on|passe|passons|lance|active|ouvre|démarre|commence|maintenant|en)\\s+)*(?:(?:en|le)\\s+)?mode (?:d')?(?:apprentissage|enseignement|apprendre)|^(?:maintenant\\s+)?(?:je vais|laisse-moi|je)\\s+(?:t'|te\\s+)(?:apprendre|apprends|montrer|montre)|^regarde (?:comment|bien|moi)|^apprends de moi",
            topicEdges = "à|a|comment|on|faire|je|fais|ça|maintenant",
            taught = "(?:(?:ok|bon|voilà|voila|et|c'est bon)[\\s,.]*)*(?:j'ai (?:fini|terminé)|c'est (?:fini|terminé|fait)|terminé|fini|voilà|voila)|(?:arrête|termine|quitte|ferme|fin du) (?:le )?(?:mode )?(?:d')?(?:apprentissage|enseignement)|(?:tu as |t'as )?(?:compris|retenu)|c'est comme ça(?: qu'on fait)?|c'est tout",
            untaught = "laisse tomber|oublie(?: ça)?|annule(?: ça)?|ne (?:retiens|garde|mémorise) pas(?: ça)?|tant pis",
            fixes = "non|c'est faux|ce n'est pas|c'est pas|pas|tu as (?:oublié|sauté|raté)|il manque|il faut|tu dois|aussi|la (?:dernière|première|deuxième|troisième)|le (?:dernier|premier|deuxième|troisième)|à la fin|au (?:début|milieu)|étape|attention|n'oublie pas|retiens|en fait|change|plutôt|avant|après",
            yes = "oui|ouais|ok|d'accord|vas-y|allez-y|envoie|envoie-le|envoie-la|envoyer|fais-le|confirme|je confirme|c'est bon|bien sûr|parfait|s'il te plaît|correct",
            no = "non|annule|arrête|pas encore|attends|ne|surtout pas|pas maintenant|laisse",
        )

        private val DE = words(
            hello = "hey|hallo|hi|he|ok|okay|na", name = "milo|mylo|mielo|meilo|millo",
            hums = "äh+m*|ähm+|hm+|mm+|ah+|oh+|öh+|na ja|ha(?:ha)*|tja",
            before = "ok|okay|bitte|jetzt|also|gut|nun|komm|so|und|nein", after = "bitte|jetzt|mal|danke|sofort",
            stops = "stopp|stop|halt|halt an|anhalten|hör auf|aufhören|warte|warte mal|moment|moment mal|genug|es reicht|abbrechen|brich ab|abbruch|lass es|lass das|lass gut sein|vergiss es|egal|nicht|mach das nicht|sei still|ruhe|leise|pause",
            rests = "tschüss|tschüs|auf wiedersehen|bis später|gute nacht|ruh dich aus|pause machen|nichts|schon gut|das war's|das wars|das war alles|du kannst gehen|schlaf|ciao",
            closes = "@ schließen|schließ @|schließe @|@ beenden|beende @|schalte @ aus|@ ausschalten|assistent beenden|assistent schließen|sprachassistent beenden|schalte den assistenten aus|beende den assistenten",
            invented = "untertitel|amara\\.org|danke fürs zuschauen|vielen dank fürs zuschauen|bis zum nächsten mal|abonnier|im auftrag des zdf|copyright wdr|^(?:vielen dank|danke|thank you|you|bye)$",
            interjects = "nein|nicht|falsch|das ist falsch|sondern|ändere|ändern|lieber|auch|und|dann|zuerst|erst|warte|tippe|drück|drücke|klick|öffne|schließ|schließe|zurück|geh zurück|nach oben|nach unten|hoch|runter|links|rechts|such|suche|wähl|wähle|nimm|der (?:erste|zweite|dritte|letzte|nächste)|die (?:erste|zweite|dritte|letzte|nächste)|das (?:erste|zweite|dritte|letzte|nächste)|ich meinte|ich meine|ich will|ich möchte|gib mir|hilf mir|weiter|mach weiter|nochmal|noch mal|benutze",
            surely = "hör auf|halt an|stopp",
            teach = "^(?:(?:bitte|jetzt|starte|öffne|aktiviere|wechsle in|geh in|in)\\s+)*(?:den\\s+|der\\s+)?(?:lernmodus|lehrmodus|lern-modus)|^(?:jetzt\\s+)?ich (?:zeige|zeig|bringe|bring) dir(?:\\s+(?:jetzt|bei|mal))*|^(?:schau|guck|sieh)(?: mir)? (?:zu|mal zu)?,?\\s*(?:wie ich)?|^lern von mir",
            topicEdges = "wie|man|ich|das|geht|macht|mache|jetzt|bei|zu",
            taught = "(?:(?:ok|okay|gut|so|und|ja)[\\s,.]*)*(?:(?:ich bin|das war's|das wars)\\s*)?(?:fertig|das war's|das wars)|(?:lernmodus|lehrmodus) (?:beenden|aus|schließen|stoppen)|beende (?:den )?(?:lernmodus|lehrmodus)|(?:hast du(?:'s| es| das)? )?(?:verstanden|gelernt|kapiert)|so (?:geht das|geht's|macht man das|wird's gemacht)",
            untaught = "vergiss es|abbrechen|lass es|lass gut sein|egal|(?:lern|merk dir|speicher) (?:das|es) nicht|nicht (?:lernen|merken|speichern)|doch nicht",
            fixes = "nein|falsch|nicht|das (?:stimmt nicht|ist falsch|fehlt)|du hast .{0,12}(?:vergessen|ausgelassen|übersprungen)|es fehlt|fehlt|auch|außerdem|soll|sollte|muss|musst|der (?:letzte|erste|zweite|dritte)|am (?:ende|anfang)|in der mitte|schritt|achtung|denk dran|merk dir|eigentlich|ändere|sondern|vorher|danach|zuletzt",
            yes = "ja|jo|jawohl|klar|ok|okay|gut|in ordnung|mach|mach das|mach es|schick|schick es|schick ab|abschicken|senden|sende|sende es|bestätigen|bestätigt|genau|richtig|passt|bitte|gerne",
            no = "nein|nee|nö|nicht|abbrechen|stopp|halt|noch nicht|warte|lieber nicht|lass",
        )

        private val RU = words(
            hello = "эй|привет|слушай|окей|ок|алло|хей|hey|hi", name = "мило|майло|милло|милоу|milo|mylo",
            hums = "э+м*|м+|хм+|а+|о+|ну+|ага|угу|ха(?:ха)*|ой",
            before = "ну|так|всё|все|давай|пожалуйста|сейчас|ладно|хорошо|ок|окей|и|да", after = "пожалуйста|сейчас|уже|спасибо|давай",
            stops = "стоп|остановись|останови|стой|хватит|прекрати|перестань|подожди|погоди|подожди минуту|отмена|отмени|отменить|отмени задачу|не надо|не нужно|не делай|забудь|неважно|замолчи|тихо|тише|пауза|достаточно|stop",
            rests = "пока|до свидания|до встречи|отдыхай|отдохни|спокойной ночи|ничего|это всё|это все|всё|иди спать|спи|свободен|свободна",
            closes = "закрой @|закрыть @|выключи @|отключи @|закрой помощника|выключи помощника|закрой голосового помощника|выключи голосового помощника|закрой ассистента|выключи ассистента",
            invented = "субтитры|спасибо за просмотр|продолжение следует|подписывайтесь|редактор субтитров|корректор|dimatorzok|до новых встреч|^(?:спасибо|thank you|you|bye)$",
            interjects = "нет|не|неправильно|не так|не то|измени|поменяй|лучше|ещё|еще|также|и|потом|затем|сначала|подожди|нажми|открой|закрой|назад|вернись|вверх|вниз|влево|вправо|найди|выбери|перв\\p{L}+|втор\\p{L}+|трет\\p{L}+|последн\\p{L}+|следующ\\p{L}+|я имел\\p{L}*|я хочу|хочу|дай|помоги|продолжай|дальше|снова|используй|поставь",
            surely = "остановись|прекрати|перестань|хватит|стоп",
            teach = "^(?:(?:давай|включи|начни|открой|запусти|перейди в|сейчас)\\s+)*режим (?:обучения|учёбы|учебы)|^(?:сейчас\\s+)?(?:я\\s+)?(?:научу тебя|покажу тебе|тебя научу|тебе покажу|покажу)|^(?:смотри|посмотри|гляди),?\\s*как|^учись у меня",
            topicEdges = "как|я|это|сейчас|надо|нужно",
            taught = "(?:(?:ну|вот|так|и|ок|всё|все)[\\s,.]*)*(?:готово|закончил|закончила|я закончил|я закончила|конец|всё|все)|(?:закончи|заверши|выключи|закрой|выйди из|останови|конец) (?:режима? )?обучени[ея]|(?:ты )?(?:понял|поняла|запомнил|запомнила)|вот так(?: это делается)?",
            untaught = "отмена|отмени|забудь|неважно|не надо|не запоминай(?: это)?|не учи(?:сь)?|передумал|передумала",
            fixes = "нет|не так|не то|неправильно|неверно|ты (?:пропустил|пропустила|забыл|забыла)|не хватает|ещё|еще|также|надо|нужно|должн\\p{L}+|последн\\p{L}+|перв\\p{L}+|втор\\p{L}+|трет\\p{L}+|в (?:конце|начале|середине)|шаг|внимание|запомни|на самом деле|измени|исправь|а не|перед|после",
            yes = "да|ага|угу|конечно|хорошо|ладно|ок|окей|отправь|отправляй|отправить|давай|подтверждаю|подтвердить|верно|правильно|можно|пожалуйста|согласен|согласна",
            no = "нет|не|не надо|не отправляй|отмена|отмени|подожди|ещё нет|еще нет|стоп|пока нет",
        )

        private val AR = words(
            hello = "يا|مرحبا|أهلا|هاي|hey|hi", name = "ميلو|مايلو|milo|mylo",
            hums = "ا+ه*|آ+ه*|م+|ه+|إم+|امم+|هم+",
            before = "حسنا|طيب|من فضلك|الآن|خلاص|يلا", after = "من فضلك|الآن|شكرا|لو سمحت",
            stops = "توقف|قف|أوقف|وقف|كفى|يكفي|خلاص|إلغاء|ألغ|الغ|الغاء|ألغ المهمة|انتظر|لحظة|لا تفعل|اتركه|انس الأمر|اسكت|اصمت|stop",
            rests = "مع السلامة|وداعا|استرح|ارتاح|لا شيء|هذا كل شيء|إلى اللقاء|تصبح على خير",
            closes = "أغلق @|اغلق @|أغلق المساعد|اغلق المساعد|أغلق المساعد الصوتي",
            invented = "شكرا للمشاهدة|اشترك|ترجمة نانسي|نانسي قنقر|^(?:شكرا|شكرًا|thank you|you|bye)$",
            interjects = "لا|ليس|خطأ|غير|بدل|أيضا|ثم|بعدها|أولا|انتظر|اضغط|افتح|أغلق|ارجع|فوق|تحت|يمين|يسار|ابحث|اختر|الأول|الثاني|الثالث|الأخير|أريد|أقصد|أعطني|ساعدني|أكمل|مرة أخرى|استخدم",
            surely = "توقف|كفى",
            teach = "^(?:(?:ابدأ|شغل|افتح|ادخل)\\s+)*وضع (?:التعلم|التعليم)|^(?:الآن\\s+)?(?:سأعلمك|أعلمك|سأريك|دعني أعلمك)|^(?:شاهد|انظر)(?:ني)? كيف",
            topicEdges = "كيف|هذا|الآن",
            taught = "(?:(?:حسنا|طيب|خلاص)\\s*)*(?:انتهيت|انتهى التعلم|انتهى التعليم|تم|خلصت)|(?:أنه|أوقف|أغلق) (?:وضع )?(?:التعلم|التعليم)|(?:هل )?(?:فهمت|تعلمت|حفظت)|هكذا",
            untaught = "إلغاء|ألغ|انس الأمر|لا تحفظ(?: هذا)?|لا تتعلم(?: هذا)?|لا يهم",
            fixes = "لا|خطأ|ليس|نسيت|ينقص|أيضا|يجب|الخطوة|الأخير|الأول|في النهاية|في البداية|انتبه|تذكر|بدل|غير|قبل|بعد",
            yes = "نعم|أجل|حسنا|تمام|أرسل|أرسلها|أرسله|موافق|أكد|تفضل|صحيح|ماشي",
            no = "لا|إلغاء|ألغ|انتظر|توقف|ليس الآن|لا ترسل",
        )
    }
}
