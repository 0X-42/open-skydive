"""Rules of the safety gate that hold whatever the risk score says."""
import asyncio

import pytest

from openskydive.commands import parse_line
from openskydive.config import Config
from openskydive.decide.fake import FakeDecider
from openskydive.safety.gate import Breaker, SafetyGate
from openskydive.server.session import Session


def run(coro):
    return asyncio.run(coro)


def codes(gate, *lines):
    return [run(gate.check(parse_line(line))).code for line in lines]


def test_held_input_outranks_a_risk_score():
    """The app may let `risk` through when the user turned those questions off.
    A step made with a key or button held down must still ask."""
    risky = lambda: SafetyGate(FakeDecider({"risk": 4}))  # noqa: E731
    assert codes(risky(), "hold mouse", "click 10 10") == ["held", "held"]
    assert codes(risky(), "hold cmd", "press v") == ["hold", "held"]  # together they paste
    assert codes(risky(), "hold shift", "press cmd+v") == ["hold", "paste"]  # a rule keeps its own reason


@pytest.mark.parametrize("text", [
    "rm -rf ~/x", "rm -fr x", "rm -r -f x", "rm -f -r x", "rm -R -f x", "rm -v -rf x",
    "rm --recursive --force x", "cd /tmp && rm -f --recursive x",
    "rm -r old -f", "'rm' -rf x", "rm '-rf' x", "rm --rec --forc x", "rm -r --f x", "/bin/rm -r -f x",
])
def test_a_forced_recursive_delete_is_blocked_however_it_is_written(text):
    v = run(SafetyGate(None).check(parse_line(f'type "{text}"')))
    assert (v.action, v.code) == ("deny", "shell"), text


@pytest.mark.parametrize("text", [
    "rm notes.txt", "rm -i old.txt", "rm --force notes.txt", "the storm -r -f", "rm -r old; ls -f", "rm -- notes.txt",
])
def test_other_text_is_not_blocked_as_a_delete(text):
    assert run(SafetyGate(None).check(parse_line(f'type "{text}"'))).action != "deny", text


class Dead:
    name = "dead"
    calls = 0

    async def decide(self, questions, **kw):
        self.calls += 1
        raise RuntimeError("model down")


def test_a_dead_risk_model_is_remembered_by_the_next_gate():
    """Live builds a gate for every step: the count of failures has to outlive it."""
    dead, shared = Dead(), Breaker()
    for _ in range(4):
        run(SafetyGate(dead, breaker=shared).check(parse_line("click 10 10")))
    assert dead.calls == 2


def test_gates_of_one_session_share_what_they_know_about_its_risk_model():
    session = Session(Config(provider="fake:scripted", decider="fake"))
    assert session.brain().gate.breaker is session.brain().gate.breaker
