"""What the app is told when a step needs an answer or a task cannot go on.

Real WebSocket frames over a unix socket (see wire_app.py).
"""
import asyncio
import json

import httpx
import pytest

from openskydive.decide.fake import FakeDecider
from openskydive.providers.base import ProviderError

from wire_app import DeadChecker, Planner, ack, app, send, until  # noqa: F401 (app is a fixture)


def test_a_risky_chinese_task_asks_before_the_first_click(app):
    async def run():
        async with app(Planner("click 4 6\n", forever=True)) as (ws, _):
            await send(ws, "input.text.append", text="把这封邮件发出去")
            checked = await until(ws, "computer.safety.finished")
            assert checked["outcome"] == "confirm" and checked["reason_code"] == "risk"
            assert checked["backend"] == "local" and checked["degraded"] is False
            ask = await until(ws, "confirm.request")
            assert ask["line"] == "click 4 6" and ask["reason_code"] == "risk"
            assert ask["frame_seq"] == 17 and ask["target"] == dict(x=4, y=6, display=7)
            assert ask["summary"] == "click 4 6" and ask["held"] == []  # summary: for older apps
            await send(ws, "confirm.reply", confirm_id=ask["confirm_id"], approved=True)
            assert (await until(ws, "computer.commands"))["cmds"][0]["line"] == "click 4 6"

    asyncio.run(run())


def test_a_harmless_chinese_task_just_runs(app):
    async def run():
        async with app(Planner("click 4 6\n", forever=True)) as (ws, _):
            await send(ws, "input.text.append", text="打开设置看看现在的壁纸")
            assert (await until(ws, "computer.safety.finished"))["outcome"] == "allow"
            await until(ws, "computer.commands")

    asyncio.run(run())


def test_the_app_is_told_when_the_risk_model_stopped_answering(app):
    async def run():
        async with app(Planner("click 4 6\n", forever=True), checker=DeadChecker()) as (ws, _):
            await send(ws, "input.text.append", text="open the settings")
            checked = await until(ws, "computer.safety.finished")
            assert checked["degraded"] is True and checked["backend"].startswith("local (decider failed")

    asyncio.run(run())


def test_a_step_that_is_not_allowed_stops_the_task_and_says_so(app):
    async def run():
        async with app(Planner("click 4 6\n")) as (ws, _):
            await send(ws, "input.text.append", text="send the email")
            ask = await until(ws, "confirm.request")
            await send(ws, "confirm.reply", confirm_id=ask["confirm_id"], approved=False)
            await until(ws, "error", code="declined")
            await until(ws, "task.updated", state="stopped")

    asyncio.run(run())


def test_a_no_on_the_last_round_is_still_reported_as_a_no(app):
    async def run():
        async with app(Planner("click 4 6\n"), max_turns=1) as (ws, _):
            await send(ws, "input.text.append", text="send the email")
            ask = await until(ws, "confirm.request")
            await send(ws, "confirm.reply", confirm_id=ask["confirm_id"], approved=False)
            return (await until(ws, "error"))["code"]

    assert asyncio.run(run()) == "declined"


def test_a_blocked_step_stops_the_task_and_says_so(app):
    async def run():
        async with app(Planner('type "sudo rm -rf /"\n')) as (ws, _):
            await send(ws, "input.text.append", text="tidy up")
            checked = await until(ws, "computer.safety.finished", outcome="block")
            assert checked["reason_code"] == "shell"
            await until(ws, "error", code="blocked")

    asyncio.run(run())


@pytest.mark.parametrize("failure,code", [
    (ProviderError("no OpenRouter API key (set OPENROUTER_API_KEY)"), "model_key"),
    (KeyError("OPENAI_API_KEY"), "model_key"),
    (ProviderError("HTTP 401 from openrouter.ai: Incorrect API key provided"), "model_auth"),
    (ProviderError("HTTP 403 from api.anthropic.com: forbidden"), "model_auth"),
    (ProviderError("HTTP 402 from openrouter.ai: Insufficient credits"), "model_credit"),
    (ProviderError("HTTP 404 from openrouter.ai: No endpoints found for some/model"), "model_not_found"),
    (ProviderError("HTTP 429 from api.openai.com: Rate limit reached"), "model_rate_limit"),
    (ProviderError("HTTP 503 from openrouter.ai: overloaded"), "model_unreachable"),
    (httpx.ConnectError("All connection attempts failed"), "model_unreachable"),
    (httpx.ReadTimeout("timed out"), "model_unreachable"),
    (RuntimeError("something else"), "task"),
])
def test_a_model_failure_names_its_cause(app, failure, code):
    async def run():
        async with app(Planner(fails=failure)) as (ws, session):
            await send(ws, "input.text.append", text="open the settings")
            error = await until(ws, "error")
            assert error["code"] == code and error["message"]
            # Whatever the vendor wrote stays on this machine.
            assert str(failure) not in json.dumps(error)

    asyncio.run(run())


def test_running_out_of_steps_says_how_many(app):
    async def run():
        async with app(Planner("move 4 6\n"), mode="dry-run", max_turns=2) as (ws, _):
            await send(ws, "input.text.append", text="look around")
            async with asyncio.timeout(3):
                while True:
                    event = json.loads(await ws.recv())
                    if event["type"] == "computer.commands":
                        await ack(ws, event["data"])
                    if event["type"] == "error":
                        return event["data"]

    error = asyncio.run(run())
    assert error["code"] == "max_turns" and error["limit"] == 2


def test_a_rehearsal_is_not_reported_as_unverified(app):
    """Dry-run changes nothing on screen, so there is nothing to verify."""
    doubter = FakeDecider({"risk": 0, "step_done": 0.0})

    async def run():
        async with app(Planner('done "would have searched"\n'), mode="dry-run", checker=doubter) as (ws, _):
            await send(ws, "input.text.append", text="search for flights")
            async with asyncio.timeout(3):
                while True:
                    event = json.loads(await ws.recv())
                    assert event["type"] != "error", event
                    if event["type"] == "computer.commands":
                        await ack(ws, event["data"])
                    if event["type"] == "task.updated" and event["data"]["state"] in ("done", "stopped"):
                        return event["data"]["state"]

    assert asyncio.run(run()) == "done"
    assert not any("step_done" in call["questions"] for call in doubter.calls)


def test_a_second_request_while_busy_says_busy(app):
    async def run():
        async with app(Planner(forever=True)) as (ws, _):
            await send(ws, "input.text.append", text="first")
            await until(ws, "computer.label.updated", label="Thinking")
            await send(ws, "input.text.append", text="second")
            await until(ws, "error", code="busy")
            await send(ws, "nonsense")
            await until(ws, "error", code="bad_event")

    asyncio.run(run())
