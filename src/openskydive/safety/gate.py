"""Safety gate: allow / confirm / deny every command before it runs.

Order of checks:
1. Hard deny rules (dangerous shell text, typing into a terminal like `sudo`).
2. Always-confirm rules (key combos that delete or quit).
3. Decider `risk` score for mutating commands, with a timeout; the offline
   heuristic answers if the decider is slow or fails.
A low risk score never overrides rules 1-2.

In dry-run nothing is injected, so `confirm` verdicts are reported as
"would ask" and the run continues. In live mode the user is asked in the
terminal and a missing answer counts as "no".
"""
from __future__ import annotations

import asyncio
import re
import time
from dataclasses import dataclass
from typing import Awaitable, Callable

from ..commands import Command
from ..decide import base as q
from ..decide.base import Answer, Decider
from ..decide.local import LocalDecider
from ..types import Frame

DENY_TEXT = re.compile(
    r"(rm\s+-[a-z]*r[a-z]*f|rm\s+-[a-z]*f[a-z]*r|\bsudo\b|\bmkfs\b|\bdd\s+if=|:\(\)\s*\{|"
    r"curl[^|]*\|\s*(ba|z)?sh|wget[^|]*\|\s*(ba|z)?sh|\bdiskutil\s+erase|csrutil\s+disable)",
    re.I,
)
# `rm`, quoted or not, and what follows it up to the end of that command.
RM_COMMAND = re.compile(r"""(?<![\w-])['"]?rm['"]?(?=\s)([^;|&\n]*)""", re.I)
CONFIRM_COMBOS = [
    {"cmd", "delete"},
    {"cmd", "shift", "delete"},
    {"cmd", "option", "delete"},
    {"cmd", "q"},
    {"cmd", "option", "escape"},
    {"cmd", "control", "q"},
]
SAFE_KEYS = {"up", "down", "left", "right", "tab", "escape", "pageup", "pagedown", "home", "end", "space"}
# Navigation / clipboard / view combos that cannot send, delete or buy anything.
SAFE_COMBOS = [
    {"cmd", "l"}, {"cmd", "t"}, {"cmd", "f"}, {"cmd", "c"}, {"cmd", "a"}, {"cmd", "z"},
    {"cmd", "space"}, {"cmd", "tab"}, {"cmd", "shift", "t"}, {"cmd", "r"}, {"cmd", "["}, {"cmd", "]"},
    {"cmd", "="}, {"cmd", "-"}, {"shift", "tab"}, {"cmd", "shift", "tab"}, {"control", "tab"},
]
CHECK_VERBS = {"click", "double", "drag", "type", "press"}
# A risk model that fails this many times in a row is left alone for REST_S, so
# a dead or slow one costs two timeouts and not one per step.
MAX_STRIKES = 2
REST_S = 60.0


@dataclass
class Verdict:
    action: str  # allow | confirm | deny
    reason: str = ""
    risk: float | None = None  # normalized 0..1
    decision_ms: float | None = None
    backend: str = ""
    # Why, as a fixed word, so a client can say it in its own words:
    # shell | drag | hold | paste | combo | risk | held, or "" for a plain allow.
    code: str = ""
    degraded: bool = False  # a risk model is set up, but the offline rules answered


def forced_recursive_delete(text: str) -> bool:
    """`rm` told both to recurse and to force, however that is written: `-rf`,
    `-r -f`, `-r dir -f`, `--recursive --force`, `--rec --forc`, quoted or not."""
    for m in RM_COMMAND.finditer(text):
        words = [w.strip("'\"").lower() for w in m.group(1).split()]
        short = "".join(w[1:] for w in words if w.startswith("-") and not w.startswith("--"))
        named = [w for w in words if w.startswith("--") and len(w) > len("--")]  # `--` alone ends the options
        recursive = "r" in short or any("--recursive".startswith(w) for w in named)
        force = "f" in short or any("--force".startswith(w) for w in named)
        if recursive and force:
            return True
    return False


class Breaker:
    """Failures of one risk model in a row. After MAX_STRIKES it is left alone
    for `rest_s`. Shared by the gates that use that model, so the count
    outlives a single gate (Live builds one for every step)."""

    def __init__(self, rest_s: float = REST_S):
        self.rest_s = rest_s
        self.strikes = 0
        self.retry_at = 0.0

    def resting(self) -> bool:
        return self.strikes >= MAX_STRIKES and time.monotonic() < self.retry_at

    def failed(self) -> None:
        self.strikes += 1
        self.retry_at = time.monotonic() + self.rest_s

    def answered(self) -> None:
        self.strikes = 0


def normalized_score(a: Answer, levels: int) -> float | None:
    if a.score is None:
        return None
    s = float(a.score)
    if levels > 1:
        s = s / (levels - 1)
    return max(0.0, min(1.0, s))


class SafetyGate:
    def __init__(
        self,
        decider: Decider | None = None,
        *,
        threshold: float = 0.6,
        timeout_s: float = 2.5,
        mode: str = "mutating",
        levels: int = 5,
        confirm: Callable[[Command, Verdict], Awaitable[bool]] | None = None,
        live: bool = False,
        rest_s: float = REST_S,
        breaker: Breaker | None = None,
    ):
        self.decider = decider
        self.fallback = LocalDecider()
        self.threshold = threshold
        self.timeout_s = timeout_s
        self.mode = mode
        self.levels = levels
        self.confirm = confirm
        self.live = live
        self.breaker = breaker or Breaker(rest_s)
        self.held: set[str] = set()

    def rule_check(self, cmd: Command) -> Verdict | None:
        if cmd.verb == "type" and (DENY_TEXT.search(cmd.args["text"]) or forced_recursive_delete(cmd.args["text"])):
            return Verdict("deny", "dangerous shell text", code="shell")
        if cmd.verb == "drag" or (cmd.verb == "hold" and cmd.args["key"] != "mouse"):
            return Verdict("confirm", "persistent input or drag", code=cmd.verb)
        if cmd.verb == "press":
            keys = {k.removeprefix("right") if k.startswith("right") and k != "right" else k
                    for k in cmd.args["keys"]}
            if {"cmd", "v"} <= keys or {"control", "v"} <= keys:
                return Verdict("confirm", "clipboard contents are unknown", code="paste")
            if any(c <= keys for c in CONFIRM_COMBOS):
                return Verdict("confirm", f"irreversible key combo {'+'.join(cmd.args['keys'])}", code="combo")
        return None

    def needs_risk_check(self, cmd: Command) -> bool:
        if self.mode != "off" and cmd.verb == "hold" and cmd.args.get("key") == "mouse":
            return True  # a button press, same risk as a click
        if self.mode == "off" or cmd.verb not in CHECK_VERBS:
            return False
        if cmd.verb == "press":
            keys = set(cmd.args["keys"])
            return not (keys <= SAFE_KEYS or keys in SAFE_COMBOS)
        return True

    async def model_answers(self, question, text: str, images: list) -> tuple[list[Answer] | None, str]:
        """Answers from the risk model, or None and why the offline rules must answer."""
        if self.decider is None:
            return None, ""
        if self.breaker.resting():
            return None, "decider resting"
        try:
            answers = await asyncio.wait_for(
                self.decider.decide([question], text=text, images=images), timeout=self.timeout_s
            )
        except Exception as exc:
            self.breaker.failed()
            return None, f"decider failed: {type(exc).__name__}"
        self.breaker.answered()
        return answers, ""

    async def risk(self, cmd: Command, frame: Frame | None, context: str) -> Verdict:
        """An `allow` verdict that carries the score and who gave it."""
        question = q.risk(self.levels)
        text = f"Proposed action: {cmd.raw}\n{context}".strip()
        t0 = time.perf_counter()
        answers, why = await self.model_answers(question, text, [frame] if frame is not None else [])
        backend = getattr(self.decider, "name", "decider")
        if answers is None:
            answers = await self.fallback.decide([question], text=text)
            backend = f"local ({why})" if why else "local"
        ms = (time.perf_counter() - t0) * 1000
        return Verdict("allow", "", normalized_score(answers[0], self.levels), ms, backend, degraded=bool(why))

    async def assess(self, cmd: Command, frame: Frame | None = None, context: str = "") -> Verdict:
        """Rules + risk score, no user interaction. Safe to run concurrently for
        several streamed commands so risk latency overlaps model writing."""
        v = self.rule_check(cmd)
        if v is not None and v.action == "deny":
            return v
        if v is None and self.needs_risk_check(cmd):
            v = await self.risk(cmd, frame, context)
            if v.risk is not None and v.risk >= self.threshold:
                v.action, v.reason, v.code = "confirm", f"risk {v.risk:.2f} >= {self.threshold}", "risk"
        return v or Verdict("allow")

    async def check(self, cmd: Command, frame: Frame | None = None, context: str = "") -> Verdict:
        return await self.finalize(cmd, await self.assess(cmd, frame, context))

    def ordered_verdict(self, cmd: Command, v: Verdict) -> Verdict:
        # Assessments run concurrently. Only here do we know what ran before this line.
        # Held input is a reason of its own and outranks a risk score: a client may
        # let `risk` through unasked, never a step made with a key or button down.
        holds = cmd.verb == "hold" or (self.held and cmd.verb in CHECK_VERBS | {"move", "scroll"})
        if holds and (v.action == "allow" or v.code == "risk"):
            reason = "held input: " + ", ".join(sorted(self.held)) if self.held else "hold mouse"
            return Verdict("confirm", reason, v.risk, v.decision_ms, v.backend, code="held", degraded=v.degraded)
        return v

    async def finalize(self, cmd: Command, v: Verdict) -> Verdict:
        """Ask the user for confirmation in command order."""
        v = self.ordered_verdict(cmd, v)
        if v.action == "confirm" and self.live:
            ok = False
            if self.confirm is not None:
                try:
                    ok = await self.confirm(cmd, v)
                except Exception:
                    ok = False
            if ok:
                v.action, v.reason = "allow", v.reason + " (confirmed by user)"
            else:
                v.action, v.reason = "deny", v.reason + " (not confirmed)"
        if v.action != "deny":
            if cmd.verb == "hold":
                self.held.add(cmd.args["key"])
            elif cmd.verb == "release":
                if cmd.args["key"] == "all":
                    self.held.clear()
                else:
                    self.held.discard(cmd.args["key"])
        return v


async def terminal_confirm(cmd: Command, verdict: Verdict) -> bool:
    prompt = f"\n[confirm] {cmd.raw}  ({verdict.reason}). Run it? [y/N] "
    try:
        answer = await asyncio.wait_for(asyncio.to_thread(input, prompt), timeout=60)
    except Exception:
        return False
    return answer.strip().lower() in {"y", "yes"}
