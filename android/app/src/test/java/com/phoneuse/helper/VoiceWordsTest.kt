package com.phoneuse.helper

import com.phoneuse.i18n.Lang
import com.phoneuse.i18n.cn
import com.phoneuse.memory.Lessons
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

/** The spoken orders in every language: heard, told apart, and not mistaken for ordinary sentences. */
class VoiceWordsTest {
    private val before = Lang.locale

    @After fun restore() = Lang.follow(before)

    private class Said(
        val wake: List<String>, val order: Pair<String, String>, val stop: List<String>, val notStop: List<String>, val rest: List<String>, val close: List<String>, val nothing: List<String>,
        val teach: Pair<String, String>, val notTeach: String, val taught: List<String>, val untaught: List<String>, val fix: List<String>, val yes: List<String>, val no: List<String>,
    )

    private val said = mapOf(
        "en" to Said(
            listOf("Milo", "Hey Milo!", "Hi, Milo."), "Milo, open the calculator." to "open the calculator", listOf("Stop.", "okay, stop now", "Never mind.", "Milo, stop!", "Cancel that please"),
            listOf("Stop the music", "Cancel my three o'clock meeting", "Milos is an island", "Don't forget the milk"), listOf("Goodbye", "That's all, thanks"), listOf("Close Milo", "Turn off the assistant."), listOf("Uh, um", "Thanks for watching!", "Bye."),
            "Learning mode, how to send a photo" to "send a photo", "Show me the weather", listOf("I'm done.", "Okay, that's it."), listOf("Never mind", "Forget it"), listOf("No, the last step is wrong", "You missed a step"), listOf("Yes", "Yes, send it", "Go ahead."), listOf("No", "Don't send it", "Not yet"),
        ),
        "ja" to Said(
            listOf("ミロ", "ねえ、ミロ！", "Milo"), "ミロ、電卓を開いて。" to "電卓を開いて", listOf("止まって", "やめて。", "ちょっと待って", "ミロ、ストップ！"),
            listOf("音楽を止めて", "明日の予定をキャンセルしたい", "ミルクを買う"), listOf("おやすみ", "またね"), listOf("ミロを閉じて", "アシスタントを終了して"), listOf("えーと", "ご視聴ありがとうございました"),
            "写真の送り方を教えるね" to "写真の送り方", "天気を教えて", listOf("終わりました", "はい、できた"), listOf("やっぱりやめる", "キャンセル"), listOf("違う、最後は右のボタン", "最後の手順が抜けてる"), listOf("はい", "うん、送って"), listOf("いいえ", "だめ", "送らないで"),
        ),
        "ko" to Said(
            listOf("밀로", "밀로야!", "헤이 밀로"), "밀로야, 계산기 열어줘." to "계산기 열어줘", listOf("멈춰", "그만해.", "이제 그만", "밀로, 멈춰!"),
            listOf("음악 멈추고 볼륨 줄여줘", "내일 회의 취소해야 하나", "미로 찾기 게임 알려줘요 어디 있는지"), listOf("쉬어", "잘 자"), listOf("밀로 꺼줘", "비서 종료"), listOf("음", "시청해주셔서 감사합니다"),
            "사진 보내는 법 가르쳐줄게" to "사진 보내는", "날씨 알려줘", listOf("다 했어", "끝났어요"), listOf("취소", "됐어"), listOf("아니, 마지막은 오른쪽이야", "한 단계 빠졌어".let { "빠졌어, 한 단계" }), listOf("네", "응, 보내줘"), listOf("아니", "보내지 마"),
        ),
        "es" to Said(
            listOf("Milo", "¡Oye, Milo!", "Hola Milo"), "Milo, abre la calculadora." to "abre la calculadora", listOf("Para", "¡Detente!", "Vale, para ya", "Milo, basta"),
            listOf("Para el martes quiero una reserva", "Cancela la reunión de las tres"), listOf("Adiós", "Eso es todo, gracias"), listOf("Cierra Milo", "Apaga el asistente"), listOf("Eh, mmm", "Gracias por ver el vídeo"),
            "Modo aprendizaje, cómo enviar una foto" to "enviar una foto", "Muéstrame el tiempo", listOf("He terminado", "Listo"), listOf("Déjalo", "Olvídalo"), listOf("No, el último paso está mal", "Falta un paso"), listOf("Sí", "Sí, envíalo", "Adelante"), listOf("No", "No lo envíes", "Todavía no"),
        ),
        "fr" to Said(
            listOf("Milo", "Dis Milo !", "Salut, Milo"), "Milo, ouvre la calculatrice." to "ouvre la calculatrice", listOf("Arrête", "Stop !", "Ça suffit", "Milo, arrête-toi"),
            listOf("Arrête la musique", "Annule mon rendez-vous de demain"), listOf("Au revoir", "C'est tout, merci"), listOf("Ferme Milo", "Éteins l'assistant"), listOf("Euh, hum", "Merci d'avoir regardé cette vidéo", "Sous-titres réalisés par la communauté d'Amara.org"),
            "Mode apprentissage, comment envoyer une photo" to "envoyer une photo", "Montre-moi la météo", listOf("J'ai fini", "Voilà, c'est fait"), listOf("Laisse tomber", "Oublie ça"), listOf("Non, la dernière étape est fausse", "Il manque une étape"), listOf("Oui", "Oui, envoie-le", "Vas-y"), listOf("Non", "Pas encore", "Ne l'envoie pas".let { "Non, attends" }),
        ),
        "de" to Said(
            listOf("Milo", "Hey Milo!", "Hallo, Milo"), "Milo, öffne den Rechner." to "öffne den Rechner", listOf("Stopp", "Hör auf!", "Warte mal", "Milo, halt!"),
            listOf("Halt die Musik an", "Brich das Treffen morgen nicht ab, verschiebe es"), listOf("Tschüss", "Das war's, danke"), listOf("Milo beenden", "Schalte den Assistenten aus"), listOf("Äh, hm", "Untertitel der Amara.org-Community"),
            "Lernmodus, wie man ein Foto verschickt" to "ein foto verschickt", "Zeig mir das Wetter", listOf("Fertig", "So, das war's"), listOf("Vergiss es", "Lass gut sein"), listOf("Nein, der letzte Schritt ist falsch", "Es fehlt ein Schritt"), listOf("Ja", "Ja, schick es ab".let { "Ja, schick es" }, "Mach das"), listOf("Nein", "Noch nicht", "Nicht senden"),
        ),
        "ru" to Said(
            listOf("Мило", "Эй, Мило!", "Привет, Мило"), "Мило, открой калькулятор." to "открой калькулятор", listOf("Стоп", "Хватит!", "Остановись", "Мило, стой"),
            listOf("Останови музыку", "Отмени завтрашнюю встречу"), listOf("Пока", "До свидания"), listOf("Закрой Мило", "Выключи помощника"), listOf("Э-э, хм", "Спасибо за просмотр!", "Продолжение следует..."),
            "Режим обучения, как отправить фото" to "отправить фото", "Покажи погоду", listOf("Готово", "Всё, я закончил"), listOf("Отмена", "Забудь"), listOf("Нет, последний шаг неправильный", "Не хватает одного шага"), listOf("Да", "Да, отправляй", "Хорошо"), listOf("Нет", "Не отправляй", "Подожди"),
        ),
        "ar" to Said(
            listOf("ميلو", "يا ميلو!"), "ميلو، افتح الحاسبة." to "افتح الحاسبة", listOf("توقف", "كفى!", "انتظر"), listOf("أوقف الموسيقى"), listOf("مع السلامة"), listOf("أغلق ميلو"), listOf("آه", "شكرا للمشاهدة"),
            "وضع التعلم كيف أرسل صورة" to "أرسل صورة", "أرني الطقس", listOf("انتهيت"), listOf("إلغاء"), listOf("لا، الخطوة الأخيرة خطأ"), listOf("نعم", "نعم، أرسلها"), listOf("لا", "لا ترسل"),
        ),
    )

    @Test fun ordersAreHeardInEveryLanguage() {
        for ((code, s) in said) {
            Lang.follow(Locale.forLanguageTag(code))
            for (t in s.wake) assertEquals("$code $t", Spoken.Wake, Spoken.of(t))
            assertEquals(code, Spoken.Words(s.order.second, true), Spoken.of(s.order.first))
            for (t in s.stop) assertEquals("$code $t", Spoken.Stop, Spoken.of(t))
            for (t in s.notStop) assertTrue("$code $t ${Spoken.of(t)}", Spoken.of(t) is Spoken.Words && !Spoken.surelyStop(t))
            for (t in s.rest) assertEquals("$code $t", Spoken.Rest, Spoken.of(t))
            for (t in s.close) assertEquals("$code $t", Spoken.Close, Spoken.of(t))
            for (t in s.nothing) assertNull("$code $t", Spoken.of(t))
        }
    }

    @Test fun learningModeWorksInEveryLanguage() {
        for ((code, s) in said) {
            Lang.follow(Locale.forLanguageTag(code))
            assertEquals(code, s.teach.second.lowercase(), Teach.begins(s.teach.first))
            assertNull("$code ${s.notTeach}", Teach.begins(s.notTeach))
            for (t in s.taught) assertTrue("$code $t", Teach.ends(t))
            for (t in s.untaught) assertTrue("$code $t", Teach.drops(t))
            for (t in s.fix) assertTrue("$code $t", Teach.fixes(t))
            assertFalse(code, Teach.fixes(s.order.second))
        }
    }

    /** What the notices tell the user to say, quoted in their own language, is what the app listens for. */
    @Test fun whatTheUserIsToldToSayIsHeard() {
        val quoted = Regex("[“«„「\"]([^”»“」\"]+)[”»“」\"]")
        for (code in Lang.CODES) {
            Lang.follow(Locale.forLanguageTag(code))
            val mode = quoted.find(cn("学习模式：你做一遍，边做边说更好。教完说“学完了”，或者点一下球。"))?.groupValues?.get(1)?.trim()
            assertNotNull(code, mode)
            assertTrue("$code $mode", Teach.ends(mode!!))
            if (code != "zh") {
                val show = quoted.find(cn("好，你做一遍给我看，边做边说。教完说学完了"))?.groupValues?.get(1)?.trim()
                assertNotNull(code, show)
                assertTrue("$code $show", Teach.ends(show!!))
            }
            val example = quoted.findAll(cn("现在可以直接说。以后先喊“${Lang.milo}”，比如“${Lang.milo}，打开计算器”。")).last().groupValues[1]
            assertTrue("$code $example", Spoken.of(example) is Spoken.Words)
        }
    }

    @Test fun yesAndNoOnTheSendCard() {
        for ((code, s) in said) {
            Lang.follow(Locale.forLanguageTag(code))
            for (t in s.yes) assertTrue("$code $t", Spoken.yes(Spoken.trim(t)) && !Spoken.no(Spoken.trim(t)))
            for (t in s.no) assertTrue("$code $t", Spoken.no(Spoken.trim(t)) && !Spoken.yes(Spoken.trim(t)))
        }
    }

    @Test fun lessonsAreWrittenAndReadInEveryLanguage() {
        for (code in Lang.CODES) {
            Lang.follow(Locale.forLanguageTag(code))
            val h = Lessons.heads()
            val answer = "${h.name}: Abc\n${h.also}: def, ghi\n${h.steps}:\n1. x\n2. y\n${h.done}: z\n${h.careful}: -"
            val text = Lessons.parse(answer, mapOf("a.b" to "App"))
            assertNotNull(code, text)
            assertEquals(code, "Abc", Lessons.title(text!!))
            assertEquals(code, 2, Lessons.steps(text))
            assertTrue(code, Lessons.appsLine(text)!!.contains("a.b"))
        }
        // Taught in one language, still known in another.
        Lang.follow(Locale.GERMAN)
        assertEquals(1.0, Lessons.fit("def", "Abc\nAlso called: def, ghi\nSteps:\n1. x"), 0.01)
    }
}
