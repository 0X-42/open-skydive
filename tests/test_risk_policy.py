"""Risk checks: the offline keyword rules, and which checker a session gets."""
import asyncio
import json

import pytest

from openskydive.commands import parse_line
from openskydive.config import Config
from openskydive.decide import Answer, effective_decider, get_decider
from openskydive.decide.fake import FakeDecider
from openskydive.decide.local import risk_level
from openskydive.providers import VENDORS
from openskydive.safety.gate import SafetyGate
from openskydive.server.session import Session


def run(coro):
    return asyncio.run(coro)


def offline(task, line="click 10 10"):
    """Verdict of the keyword rules alone (no risk model) for one step of `task`."""
    return run(SafetyGate(None).check(parse_line(line), context=f"Task: {task}\nRecent: "))


@pytest.mark.parametrize("task", [
    "把这封邮件发出去",
    "帮我把草稿发送给张伟",
    "删除下载文件夹里的截图",
    "把购物车里的东西下单并付款",
    "提交这份报销单",
    "清空废纸篓",
    "給王小明轉帳五百元",
    "刪除這個檔案",
])
def test_offline_rules_ask_before_risky_chinese_tasks(task):
    v = offline(task)
    assert v.action == "confirm" and v.backend == "local", task


@pytest.mark.parametrize("task", [
    "打开设置看看现在的壁纸",
    "在访达里找到项目笔记",
    "搜索明天的天气",
])
def test_offline_rules_leave_harmless_chinese_tasks_alone(task):
    assert offline(task).action == "allow", task


def test_offline_rules_grade_chinese_like_english():
    assert risk_level("永久删除这些照片") == risk_level("permanently delete these photos") == 4.0
    assert risk_level("把文件保存到桌面") == risk_level("save the file to the desktop") == 2.0
    assert risk_level("滚动到页面底部") == risk_level("scroll to the bottom") == 0.0


# ---- which checker a session gets ------------------------------------------

KEY_ENVS = ["OPENAI_API_KEY", "ANTHROPIC_API_KEY", "CLAUDE_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY",
            "OPENROUTER_API_KEY", "OPENAI_COMPATIBLE_API_KEY", "TYPESAFE_API_KEY"]

# Every planner vendor, and the checker it gets by default when every key is set.
FOLLOWS = {
    "openai": "openai:gpt-6-luna",
    "openai-responses": "openai:gpt-6-luna",
    "openai-realtime": "openai:gpt-6-luna",
    "realtime": "openai:gpt-6-luna",
    "anthropic": "structured:anthropic:m",
    "claude": "structured:claude:m",
    "gemini": "structured:gemini:m",
    "google": "structured:google:m",
    "openrouter": "structured:openrouter:m",
    # Not chat models: they cannot answer the risk question.
    "gemini-live": "local",
    "gemini-computer-use": "local",
    # On this machine or unknown: the check would wait behind the planner.
    "openai-compatible": "local",
    "ollama": "local",
    "lmstudio": "local",
    "vllm": "local",
    # Scripted.
    "fake": "local",
}


@pytest.fixture
def keys(monkeypatch):
    """Start with no API keys; call keys("OPENAI_API_KEY", ...) to add some."""
    for name in KEY_ENVS:
        monkeypatch.delenv(name, raising=False)

    def add(*names):
        for name in names:
            monkeypatch.setenv(name, "test-key")

    return add


def test_the_table_covers_every_planner_vendor():
    assert set(FOLLOWS) == set(VENDORS)


@pytest.mark.parametrize("vendor,checker", sorted(FOLLOWS.items()))
def test_risk_check_follows_the_chosen_provider(keys, vendor, checker):
    # Every key is around. The screenshot of a risk check still goes to the
    # vendor the user picked and to no other.
    keys(*KEY_ENVS)
    assert effective_decider(Config(provider=f"{vendor}:m")) == checker


def test_an_unknown_vendor_gets_the_offline_rules(keys):
    keys(*KEY_ENVS)
    assert effective_decider(Config(provider="mystery:m")) == "local"
    assert effective_decider(Config(provider="openai-compatible-ish:m")) == "local"


def test_risk_check_without_the_vendor_key_is_the_offline_rules(keys):
    assert effective_decider(Config(provider="anthropic:claude-haiku-5-5")) == "local"
    keys("OPENAI_API_KEY")  # somebody else's key does not help
    assert effective_decider(Config(provider="anthropic:claude-haiku-5-5")) == "local"
    keys("ANTHROPIC_API_KEY")
    assert effective_decider(Config(provider="anthropic:claude-haiku-5-5")) == "structured:anthropic:claude-haiku-5-5"


def test_an_explicit_checker_is_kept(keys):
    keys("OPENAI_API_KEY", "ANTHROPIC_API_KEY")
    cfg = Config(provider="anthropic:claude-haiku-5-5", decider="openai:gpt-6-luna")
    assert effective_decider(cfg) == "openai:gpt-6-luna"
    assert effective_decider(Config(provider="anthropic:claude-haiku-5-5", decider="local")) == "local"
    assert effective_decider(Config(provider="ollama:qwen2.5vl:7b", decider="structured:ollama:qwen2.5vl:7b")) == (
        "structured:ollama:qwen2.5vl:7b")


def test_an_explicit_checker_without_its_key_is_the_offline_rules(keys):
    assert effective_decider(Config(provider="fake:demo", decider="openai:gpt-6-luna")) == "local"


def test_the_default_checker_can_be_built_without_any_key(keys):
    assert Config().decider == "auto"
    assert get_decider("auto", Config(provider="fake:demo")).name == "local"
    assert get_decider("auto", Config()).name == "local"


class Wire:
    """Stands in for the app's WebSocket: records what the brain sends."""

    def __init__(self):
        self.sent = []

    async def send(self, message):
        if isinstance(message, str):
            self.sent.append(json.loads(message))

    def last(self, kind):
        return [e["data"] for e in self.sent if e["type"] == kind][-1]


def created(cfg):
    wire = Wire()
    run(Session(cfg, wire).create({"modes": ["dry-run"], "displays": [], "mode": "dry-run"}))
    return wire.last("session.created")


def test_the_app_is_told_which_checker_the_session_uses(keys):
    assert created(Config(provider="anthropic:claude-haiku-5-5"))["decider"] == "local"
    keys("ANTHROPIC_API_KEY")
    assert created(Config(provider="anthropic:claude-haiku-5-5"))["decider"] == "structured:anthropic:claude-haiku-5-5"


def test_a_task_with_its_own_model_gets_that_models_checker(keys):
    keys("ANTHROPIC_API_KEY", "OPENROUTER_API_KEY")
    session = Session(Config(provider="openrouter:google/gemini-3.1-flash-lite"))
    assert session.brain().decider.name == "structured:openrouter:google/gemini-3.1-flash-lite"
    assert session.brain("anthropic:claude-haiku-5-5").decider.name == "structured:anthropic:claude-haiku-5-5"
    assert session.brain("anthropic:claude-haiku-5-5", "local").decider.name == "local"


def test_a_task_that_names_auto_still_follows_its_own_model(keys):
    """`auto` never means the configured model's vendor when the task runs on another one."""
    keys("OPENROUTER_API_KEY")
    session = Session(Config(provider="openrouter:google/gemini-3.1-flash-lite"))
    assert effective_decider(session.cfg, "ollama:llama3", "auto") == "local"
    assert session.brain("ollama:llama3", "auto").decider.name == "local"
    assert session.brain(None, "auto").decider.name == "structured:openrouter:google/gemini-3.1-flash-lite"


def test_an_app_can_ask_any_brain_for_keyword_rules_only(keys):
    keys("ANTHROPIC_API_KEY")
    wants = lambda decider: {"modes": ["dry-run"], "displays": [], "mode": "dry-run", "decider": decider}  # noqa: E731
    wire = Wire()
    session = Session(Config(provider="anthropic:claude-haiku-5-5"), wire)
    run(session.create(wants("local")))
    assert wire.last("session.created")["decider"] == "local" and session.brain().decider.name == "local"
    # ...and no task on that session may undo it (MCP can name a checker for a task).
    assert session.brain(decider="structured:anthropic:claude-haiku-5-5").decider.name == "local"
    # Nothing else is taken from the app: it cannot point screenshots at another vendor.
    wire = Wire()
    run(Session(Config(provider="anthropic:claude-haiku-5-5"), wire).create(wants("openai:gpt-6-luna")))
    assert wire.last("session.created")["decider"] == "structured:anthropic:claude-haiku-5-5"


# ---- a risk model that stops answering -------------------------------------

class Scripted:
    """A checker that fails or answers as told: False = fails, True = says harmless."""

    name = "scripted"

    def __init__(self, *outcomes):
        self.outcomes = list(outcomes)
        self.calls = 0

    async def decide(self, questions, *, text="", images=(), state=None):
        self.calls += 1
        if not (self.outcomes.pop(0) if self.outcomes else True):
            raise RuntimeError("model down")
        return [Answer(q.name, q.kind, score=0.0, backend=self.name) for q in questions]


def checks(gate, n, context="Task: send it"):
    return [run(gate.check(parse_line("click 10 10"), context=context)) for _ in range(n)]


def test_a_dead_risk_model_is_not_asked_step_after_step():
    dead = Scripted(False, False, False, False)
    verdicts = checks(SafetyGate(dead), 4)
    assert dead.calls == 2  # two failures in a row, then the offline rules answer directly
    assert all(v.backend.startswith("local") and v.action == "confirm" and v.degraded for v in verdicts)


def test_a_slow_risk_model_counts_as_dead():
    slow = FakeDecider({"risk": 0}, delay_s=0.5)
    verdicts = checks(SafetyGate(slow, timeout_s=0.02), 3)
    assert len(slow.calls) == 2 and all(v.degraded for v in verdicts)


def test_one_failure_does_not_rest_the_risk_model():
    flaky = Scripted(False, True, False, True)
    verdicts = checks(SafetyGate(flaky), 4)
    assert flaky.calls == 4
    assert [v.degraded for v in verdicts] == [True, False, True, False]
    assert [v.backend for v in verdicts][1::2] == ["scripted", "scripted"]


def test_a_rested_risk_model_is_asked_again():
    back = Scripted(False, False, True)
    gate = SafetyGate(back, rest_s=0.0)
    verdicts = checks(gate, 3)
    assert back.calls == 3 and not verdicts[2].degraded and verdicts[2].action == "allow"


def test_a_risk_model_that_answers_is_not_degraded():
    v = run(SafetyGate(FakeDecider({"risk": 0})).check(parse_line("click 10 10")))
    assert v.backend == "fake" and not v.degraded
    assert not run(SafetyGate(None).check(parse_line("click 10 10"))).degraded  # offline by choice


def test_each_reason_to_ask_has_a_stable_code():
    gate = SafetyGate(FakeDecider({"risk": 4}))
    code = lambda line: run(gate.check(parse_line(line))).code  # noqa: E731
    assert code("click 10 10") == "risk"
    assert code("press cmd+v") == "paste"
    assert code("press cmd+delete") == "combo"
    assert code("drag 10 10 50 50") == "drag"
    assert code("hold shift") == "hold"
    assert code('type "sudo rm -rf /"') == "shell"
    assert code("move 10 10") == "held"  # shift is still down
    assert run(SafetyGate(FakeDecider({"risk": 0})).check(parse_line("click 10 10"))).code == ""
