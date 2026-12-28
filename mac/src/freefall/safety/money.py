"""真钱还是游戏币（本机定制）。

“完全放手”打开以后，只有花真钱还要问；游戏里的金币、元宝、点券随时都不算花钱。
和手机版 agent/HandsOff.kt 的 GameMoney 是同一套规矩。
"""

from __future__ import annotations

import re
from collections.abc import Iterable

# 这一步像是要付钱。宁可多认一个，也不漏掉。
PAYS = re.compile(
    r"付款|支付|购买|購買|下单|下單|买单|結賬|结账|结算|去结|付费|付費|续费|續費|转账|轉帳|转帐|汇款|充值|提交订单|确认订单|开通会员|订阅|打赏|红包|买|買|"
    r"購入|支払|決済|送金|注文|レジ|課金|결제|구매|구입|송금|이체|주문|충전|"
    r"\b(?:pay\w*|buy\w*|purchas\w*|check\s?out|place\s+(?:an?\s+|the\s+|your\s+)?orders?|order\s+now|transfer\s+money|send\s+money|wire\w*|subscribe|top[\s-]?up|donat\w*)\b|"
    r"\b(?:pag(?:o|ar|a|ue)|compr(?:a|ar|e)|transferencia|transferir|payer|paie|acheter|achète|virement|commander)\b|"
    r"\b(?:bezahl\w*|zahl(?:e|en|ung)|kauf\w*|überweis\w*|bestell\w*)\b|оплат\w*|заплат\w*|купи\w*|перевести\s+деньги|شراء|ادفع|दفع",
    re.I,
)
PLAY = re.compile(
    r"金币|银币|铜币|银两|元宝|仙玉|仙石|灵石|点券|点卷|钻石|宝石|水晶|体力|活力|积分|代币|游戏币|金豆|魔石|原石|星琼|绑玉|勾玉|魂玉|"
    r"\b(?:gold|coins?|gems?|diamonds?|crystals?|points|tokens?|in-game)\b|ゴールド|ジェム|골드|보석|다이아",
    re.I,
)
REAL = re.compile(
    r"[¥￥$€£₩]|人民币|支付宝|微信支付|微信零钱|银行卡|信用卡|云闪付|花呗|充值|月卡|话费|\d\s*(?:元(?!宝)|块钱|美元|日元|円|원)|"
    r"\b(?:rmb|cny|usd|jpy|alipay|paypal|visa|apple pay|google pay)\b",
    re.I,
)
# 收银台：在这些应用里说要花钱，一律当真。
TILLS = re.compile(r"支付宝|alipay|微信|wechat|app store|paypal|云闪付|wallet|钱包|银行|\bbank", re.I)
BROWSERS = re.compile(r"safari|chrome|firefox|edge|arc\b|opera|brave|vivaldi|浏览器|browser", re.I)


def is_play(said: str, app: str | None, screen: Iterable[str] | None) -> bool:
    """这一步花的只是游戏币：写明了是游戏币，又一点真钱的影子都没有。

    said: 这一步和任务里写的话。screen: 屏幕上读得到的字，读不到就是 None。"""
    if not PLAY.search(said) or REAL.search(said) or TILLS.search(app or ""):
        return False
    words = "\n".join(screen) if screen is not None else ""
    if BROWSERS.search(app or "") and not words.strip():
        return False  # 网页上读不到字，看不出是不是真钱
    return not REAL.search(words)


def real_money(step: str, task: str, app: str | None, screen: Iterable[str] | None) -> bool:
    """放手以后还要不要问。step: 这一步自己的字（按钮名、要输入的话），task: 用户的话。"""
    words = None if screen is None else list(screen)
    if is_play(f"{step}\n{task}", app, words):
        return False
    if PAYS.search(step):
        return True
    # 点的地方没有名字：任务要花钱、屏幕上又有付钱的按钮（或者读不到按钮），就问一声。
    return bool(PAYS.search(task)) and (not words or any(PAYS.search(w) or REAL.search(w) for w in words))
