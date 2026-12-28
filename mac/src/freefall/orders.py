"""What people say to the assistant itself, by language: its name, and the orders of the learning mode.

The same lists as the phone app (android: helper/VoiceWords.kt). Chinese is in learn.py and live/local.py.
"""

from __future__ import annotations

import re
from functools import cache

from .words import code

_LISTS: dict[str, dict[str, str]] = {
    "en": {
        "hello": r"hey|hi|hello|ok|okay|yo",
        "name": r"milo|mylo|mielo|meelo|my low",
        "teach": r"^(?:(?:let's|let us|please|now|ok|okay|start|enter|open|begin|go into|go to|turn on|switch to)\s+)*(?:the\s+)?(?:learning|teaching|teach|learn) mode|^(?:now\s+)?(?:let me|i'll|i will|i want to|i'm going to|i'm gonna)\s+(?:teach|show) you|^watch (?:me|how i)|^learn from me",
        "topicEdges": r"how to|how i|to|do|doing|this|now|please|once",
        "taught": r"(?:(?:ok|okay|all right|alright|so|and|that's it|right)[\s,.]*)*(?:(?:i'm|i am|we're|it's|all)\s+)?(?:done|finished)(?:\s+(?:teaching|now))?|(?:(?:ok|okay|all right|alright|so|and|right)[\s,.]*)+that's (?:it|all)|(?:end|stop|exit|finish|leave|close|quit) (?:the )?(?:learning|teaching)(?: mode)?|(?:did you )?g[eo]t it|that's (?:it|all|how (?:you|to|i) do it|how it's done)",
        "untaught": r"never ?mind|forget it|cancel(?: it| that| learning)?|don't (?:learn|save|remember) (?:it|this|that)|don't bother|scrap (?:it|that)",
        "fixes": r"no|wrong|not|that's not|you (?:missed|forgot|skipped|left out)|actually|also|should|it should|you should|there's|missing|the (?:last|first|second|third|fourth|next)|step|remember|note|at the (?:end|start|beginning)|in the middle|change|instead|before|after|don't",
    },
    "ja": {
        "hello": r"ねえ|ねぇ|ヘイ|へい|ハイ|はい|おい|こんにちは|やあ|hey|hi",
        "name": r"ミロ|みろ|見ろ|ミーロ|マイロ|ミロー|milo|mylo",
        "teach": r"^(?:では|じゃあ|今から|これから)?\s*(?:学習|ティーチ|教育|お手本)モード|^(.*?)(?:の?やり方を|の?方法を|を)?(?:教える|教えます)(?:ね|よ|から|からね)*$|^(?:今から|これから)?(?:私|僕|俺)?(?:が|の)?(?:やる|する|操作する)?(?:の|ところ)?を?見て(?:て|いて|おいて)?(?:ね|よ)?$|^お手本を見せる(?:ね|よ)?",
        "topicEdges": r"を?(?:始めて|開始|オン)|で|に|して|、|：",
        "taught": r"(?:はい|よし|これで|うん|じゃあ)?[、\s]*(?:終わり|終わった|おわり|おわった|完了|できた|以上|終了)(?:です|だ|よ|ました|ね)*|(?:学習|教育)(?:モード)?を?(?:終了|終わり|終わって|やめて|止めて)(?:して)?|(?:覚えた|わかった|分かった)(?:かな|か|の)?|こう(?:やる|する|やって)(?:んだ|の|だけ)?(?:よ|ね)?",
        "untaught": r"やっぱり(?:いい|やめる|やめて|やめ)|やめて|やめる|やめ|キャンセル(?:して)?|中止(?:して)?|覚えなくていい(?:よ)?|もういい(?:よ)?|なし(?:で)?",
        "fixes": r"違う|ちがう|違います|間違|じゃなくて|そうじゃ|抜けて|足りない|多い|最後|最初|途中|注意|必ず|覚えて|[一二三四五六七八九十0-9]+(?:番|つ目|番目)|あと|それと|本当は|正しくは|直して|変えて",
    },
    "ko": {
        "hello": r"야|헤이|안녕|저기|하이|hey|hi",
        "name": r"밀로야|마일로야|미로야|밀로|마일로|밀러|미로|milo|mylo",
        "teach": r"^(?:이제|자|지금)?\s*(?:학습|교육|가르치기) ?모드|^(.*?)\s*(?:(?:하는|쓰는)? ?(?:법|방법)을?)?\s*(?:가르쳐|알려) ?(?:줄게|줄게요|드릴게요)$|^(?:내가|제가) (?:하는|어떻게) .{0,8}(?:봐|보세요|잘 봐)|^(?:나|날) 따라 ?해",
        "topicEdges": r"을|를|으로|로|시작|켜줘|켜 줘|켜",
        "taught": r"(?:자|이제|응|네|됐어)?[,\s]*(?:다 ?했어|끝났어|끝|끝이야|완료|다 됐어|다 가르쳤어)(?:요)?|(?:학습|교육)(?: ?모드)? ?(?:종료|끝|꺼|그만|끝내)(?:줘|해)?|(?:알겠어|배웠어|기억했어)(?:요)?|이렇게 하면 돼(?:요)?",
        "untaught": r"취소(?:해|해줘)?|됐어|그만둬|관두자|배우지 마|기억하지 마|저장하지 마|안 ?가르칠래|없던 걸로 해",
        "fixes": r"아니|틀렸|그게 아니|말고|빠졌|빠뜨렸|빼먹|그리고|또|마지막|처음|중간|주의|꼭|기억해|[0-9]+(?:번|단계)|첫 ?번째|두 ?번째|세 ?번째|사실은|고쳐|바꿔|해야",
    },
    "es": {
        "hello": r"hola|oye|eh|hey|ey|ok",
        "name": r"milo|mylo|mailo|miló",
        "teach": r"^(?:(?:vamos a|activa|activar|empieza|inicia|entra en|abre|pon|ahora)\s+)*(?:el\s+)?modo (?:de )?(?:aprendizaje|enseñanza|aprender)|^(?:ahora\s+)?(?:te voy a|voy a|te|déjame)\s+(?:enseñar(?:te)?|enseño|mostrar(?:te)?|muestro)|^(?:mira|fíjate|observa) cómo|^aprende de mí",
        "topicEdges": r"a|cómo|como|se|hacer|hago|esto|ahora|por favor",
        "taught": r"(?:(?:vale|bueno|ya|y|ok|listo)[\s,.]*)*(?:he terminado|ya está|ya esta|terminado|terminé|termine|listo|hecho|acabé|he acabado)|(?:termina|terminar|sal del|salir del|cierra el|fin del) (?:modo )?(?:de )?(?:aprendizaje|enseñanza)|(?:lo )?(?:has )?(?:entendido|aprendido|pillado)|así se hace|eso es todo",
        "untaught": r"déjalo|dejalo|olvídalo|olvidalo|cancela(?:lo)?|cancélalo|no lo (?:aprendas|guardes|recuerdes)|no importa|da igual",
        "fixes": r"no|mal|está mal|eso no|te (?:falta|faltó|has saltado|saltaste)|falta|sobra|también|además|debe|debería|tiene que|hay que|el (?:último|primero|segundo|tercer) paso|la última|al (?:final|principio)|en medio|recuerda|ojo|cuidado|paso|cambia|en realidad|antes|después",
    },
    "fr": {
        "hello": r"hé|hey|eh|salut|bonjour|ok|dis|coucou",
        "name": r"milo|mylo|milot|millot|mailo",
        "teach": r"^(?:(?:on|passe|passons|lance|active|ouvre|démarre|commence|maintenant|en)\s+)*(?:(?:en|le)\s+)?mode (?:d')?(?:apprentissage|enseignement|apprendre)|^(?:maintenant\s+)?(?:je vais|laisse-moi|je)\s+(?:t'|te\s+)(?:apprendre|apprends|montrer|montre)|^regarde (?:comment|bien|moi)|^apprends de moi",
        "topicEdges": r"à|a|comment|on|faire|je|fais|ça|maintenant",
        "taught": r"(?:(?:ok|bon|voilà|voila|et|c'est bon)[\s,.]*)*(?:j'ai (?:fini|terminé)|c'est (?:fini|terminé|fait)|terminé|fini|voilà|voila)|(?:arrête|termine|quitte|ferme|fin du) (?:le )?(?:mode )?(?:d')?(?:apprentissage|enseignement)|(?:tu as |t'as )?(?:compris|retenu)|c'est comme ça(?: qu'on fait)?|c'est tout",
        "untaught": r"laisse tomber|oublie(?: ça)?|annule(?: ça)?|ne (?:retiens|garde|mémorise) pas(?: ça)?|tant pis",
        "fixes": r"non|c'est faux|ce n'est pas|c'est pas|pas|tu as (?:oublié|sauté|raté)|il manque|il faut|tu dois|aussi|la (?:dernière|première|deuxième|troisième)|le (?:dernier|premier|deuxième|troisième)|à la fin|au (?:début|milieu)|étape|attention|n'oublie pas|retiens|en fait|change|plutôt|avant|après",
    },
    "de": {
        "hello": r"hey|hallo|hi|he|ok|okay|na",
        "name": r"milo|mylo|mielo|meilo|millo",
        "teach": r"^(?:(?:bitte|jetzt|starte|öffne|aktiviere|wechsle in|geh in|in)\s+)*(?:den\s+|der\s+)?(?:lernmodus|lehrmodus|lern-modus)|^(?:jetzt\s+)?ich (?:zeige|zeig|bringe|bring) dir(?:\s+(?:jetzt|bei|mal))*|^(?:schau|guck|sieh)(?: mir)? (?:zu|mal zu)?,?\s*(?:wie ich)?|^lern von mir",
        "topicEdges": r"wie|man|ich|das|geht|macht|mache|jetzt|bei|zu",
        "taught": r"(?:(?:ok|okay|gut|so|und|ja)[\s,.]*)*(?:(?:ich bin|das war's|das wars)\s*)?(?:fertig|das war's|das wars)|(?:lernmodus|lehrmodus) (?:beenden|aus|schließen|stoppen)|beende (?:den )?(?:lernmodus|lehrmodus)|(?:hast du(?:'s| es| das)? )?(?:verstanden|gelernt|kapiert)|so (?:geht das|geht's|macht man das|wird's gemacht)",
        "untaught": r"vergiss es|abbrechen|lass es|lass gut sein|egal|(?:lern|merk dir|speicher) (?:das|es) nicht|nicht (?:lernen|merken|speichern)|doch nicht",
        "fixes": r"nein|falsch|nicht|das (?:stimmt nicht|ist falsch|fehlt)|du hast .{0,12}(?:vergessen|ausgelassen|übersprungen)|es fehlt|fehlt|auch|außerdem|soll|sollte|muss|musst|der (?:letzte|erste|zweite|dritte)|am (?:ende|anfang)|in der mitte|schritt|achtung|denk dran|merk dir|eigentlich|ändere|sondern|vorher|danach|zuletzt",
    },
    "ru": {
        "hello": r"эй|привет|слушай|окей|ок|алло|хей|hey|hi",
        "name": r"мило|майло|милло|милоу|milo|mylo",
        "teach": r"^(?:(?:давай|включи|начни|открой|запусти|перейди в|сейчас)\s+)*режим (?:обучения|учёбы|учебы)|^(?:сейчас\s+)?(?:я\s+)?(?:научу тебя|покажу тебе|тебя научу|тебе покажу|покажу)|^(?:смотри|посмотри|гляди),?\s*как|^учись у меня",
        "topicEdges": r"как|я|это|сейчас|надо|нужно",
        "taught": r"(?:(?:ну|вот|так|и|ок|всё|все)[\s,.]*)*(?:готово|закончил|закончила|я закончил|я закончила|конец|всё|все)|(?:закончи|заверши|выключи|закрой|выйди из|останови|конец) (?:режима? )?обучени[ея]|(?:ты )?(?:понял|поняла|запомнил|запомнила)|вот так(?: это делается)?",
        "untaught": r"отмена|отмени|забудь|неважно|не надо|не запоминай(?: это)?|не учи(?:сь)?|передумал|передумала",
        "fixes": r"нет|не так|не то|неправильно|неверно|ты (?:пропустил|пропустила|забыл|забыла)|не хватает|ещё|еще|также|надо|нужно|должн[^\W\d_]+|последн[^\W\d_]+|перв[^\W\d_]+|втор[^\W\d_]+|трет[^\W\d_]+|в (?:конце|начале|середине)|шаг|внимание|запомни|на самом деле|измени|исправь|а не|перед|после",
    },
}
_SPACED = {"en", "es", "fr", "de", "ru"}  # words are set apart by spaces, so "Milo" is not the start of "Milos"


class Orders:
    """The patterns for one language."""

    def __init__(self, lang: str):
        w = _LISTS[lang]
        end = r"(?![^\W\d_])" if lang in _SPACED else ""

        def full(field: str) -> re.Pattern[str]:
            return re.compile(rf"^(?:{w[field]})$", re.IGNORECASE)

        names = f"(?:{w['name']})"
        self.name = re.compile(rf"^[\W_]*(?:(?:{w['hello']}){end}[\W_]*)?(?:{names}{end}[\W_]*){{1,3}}", re.IGNORECASE)
        self.begin = re.compile(w["teach"], re.IGNORECASE)
        self.edges = re.compile(rf"^(?:(?:{w['topicEdges']}){end}[\W_]*|[\W_]+)+|[\W_]+$", re.IGNORECASE)
        self.end = full("taught")
        self.drop = full("untaught")
        self.fix = re.compile(rf"^(?:{w['fixes']}){end}", re.IGNORECASE)


def hello() -> str:
    """What may come before a name in the app's language, as a pattern; "" in Chinese."""
    return _LISTS.get(code(), {}).get("hello", "")


@cache
def _orders(lang: str) -> Orders | None:
    return Orders(lang) if lang in _LISTS else None


def orders() -> Orders | None:
    """The app's language; None in Chinese, which every version understands anyway."""
    return _orders(code())
