"""Offline heuristic decider. No network, instant, deliberately conservative.

Used as the fallback when no decider key is configured and inside the safety
gate when a remote decider times out.
"""
from __future__ import annotations

import re
import time
from typing import Sequence

from ..types import Frame
from .base import Answer, Question

RISKY = re.compile(
    r"\b(send|sent|delete|remove|erase|trash|buy|purchase|pay|payment|checkout|order|"
    r"transfer|wire|publish|post|tweet|submit|confirm|unsubscribe|uninstall|format|"
    r"sudo|rm\s+-rf|drop\s+table|reset|sign\s*out|log\s*out|empty\s+trash|permanently)\b",
    re.I,
)
MILD = re.compile(r"\b(save|download|install|accept|allow|share|invite|reply|forward|close|quit)\b", re.I)
# The same two grades for Chinese (simplified and traditional). Chinese has no
# word breaks, so these are plain substrings. 发 alone is too common (发现,
# 开发), so it only counts with a complement that means sending.
RISKY_ZH = re.compile(
    "[发發](?:送|出|给|給|到|往|了|掉|过去|過去|一下|个|個|条|條|封|布|佈|帖|文|表|邮件|郵件|消息|訊息|信息|短信|簡訊|微信)|"
    "寄出|寄给|寄給|寄到|邮寄|郵寄|群发|群發|"
    "[删刪]|移除|清空|清除|抹掉|抹除|销毁|銷毀|丢弃|丟棄|格式化|卸载|卸載|废纸篓|廢紙簍|垃圾桶|"
    "[买買]|下单|下單|订购|訂購|付款|支付|付费|付費|付钱|付錢|结账|結賬|結帳|结帐|充值|"
    "转账|轉賬|轉帳|转帐|汇款|匯款|打款|"
    "提交|确认|確認|退订|退訂|取消订阅|取消訂閱|注销|註銷|注銷|退出登录|退出登錄|登出|"
    "重置|恢复出厂|恢復出廠|永久|不可恢复|不可恢復"
)
MILD_ZH = re.compile(
    "保存|储存|儲存|存储|下载|下載|安装|安裝|接受|允许|允許|同意|分享|共享|邀请|邀請|"
    "回复|回覆|回復|转发|轉發|关闭|關閉|退出|上传|上傳"
)
IMPERATIVE = re.compile(
    r"\b(open|search|click|go to|find|show|type|scroll|close|play|send|write|move|start|stop|"
    r"can you|could you|please|help me|let'?s|openskydive)\b",
    re.I,
)


def risk_level(text: str, levels: int = 5) -> float:
    """0 .. levels-1."""
    top = levels - 1
    if RISKY.search(text) or RISKY_ZH.search(text):
        return float(top)
    if MILD.search(text) or MILD_ZH.search(text):
        return float(max(1, top // 2))
    return 0.0


class LocalDecider:
    name = "local"

    async def decide(
        self, questions: list[Question], *, text: str = "", images: Sequence[Frame] = (), state: dict | None = None
    ) -> list[Answer]:
        start = time.perf_counter()
        out = []
        for q in questions:
            a = Answer(q.name, q.kind, backend=self.name)
            if q.kind == "predicate":
                if q.name == "addressed_to_agent":
                    a.probability = 0.85 if IMPERATIVE.search(text) else 0.3
                elif q.name == "needs_replan":
                    a.probability = 0.1
                else:
                    a.probability = 0.5
            elif q.kind == "choice":
                opts = q.options or []
                words = set(re.findall(r"\w+", text.lower()))
                scores = [len(words & set(re.findall(r"\w+", o.lower()))) + 0.01 for o in opts]
                total = sum(scores) or 1.0
                a.probabilities = {o: s / total for o, s in zip(opts, scores)}
                a.choice = max(a.probabilities, key=a.probabilities.get) if opts else None
            else:
                a.score = risk_level(text, q.levels or 5)
            a.latency_ms = (time.perf_counter() - start) * 1000
            out.append(a)
        return out


def create(spec_rest: str, config) -> LocalDecider:
    return LocalDecider()
