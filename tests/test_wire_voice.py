"""What the app is told when speech or a live session cannot go on, and that
the app has its own words for every code the brain can send.
"""
import asyncio
import json

import pytest

from openskydive.live.base import LiveEvent
from openskydive.providers.base import ProviderError

from wire_app import HEADER, Planner, app, send, until  # noqa: F401 (app is a fixture)


@pytest.mark.parametrize("stt,code", [
    ("openai:gpt-4o-mini-transcribe", "stt_key"),  # no OpenAI key in this test
    ("fake:", "no_speech"),
])
def test_speech_that_cannot_become_a_task_says_why(app, stt, code):
    async def run():
        async with app(Planner(forever=True), stt=stt) as (ws, _):
            await ws.send(HEADER.pack(2, 0, 1) + bytes(160))
            await send(ws, "input.audio.end")
            await until(ws, "error", code=code)

    asyncio.run(run())


def test_speech_while_busy_says_busy(app):
    async def run():
        async with app(Planner(forever=True), stt="fake:second") as (ws, _):
            await send(ws, "input.text.append", text="first")
            await until(ws, "computer.label.updated", label="Thinking")
            await ws.send(HEADER.pack(2, 0, 1) + bytes(160))
            await send(ws, "input.audio.end")
            await until(ws, "error", code="busy")

    asyncio.run(run())


def test_speech_for_the_demo_model_outside_a_rehearsal_says_why(app):
    async def run():
        async with app(provider="fake:demo", stt="fake:search") as (ws, _):
            await ws.send(HEADER.pack(2, 0, 1) + bytes(160))
            await send(ws, "input.audio.end")
            await until(ws, "error", code="dry_run_only")

    asyncio.run(run())


def test_live_without_a_key_says_so(app):
    async def run():
        async with app(live_provider="gemini-live:gemini-4-live", grounder="") as (ws, _):
            await send(ws, "live.start")
            state = await until(ws, "live.state", on=False)
            assert state["code"] == "live_key"
            await until(ws, "error", code="live_key")

    asyncio.run(run())


def test_live_that_the_model_ends_says_so_and_can_start_again(app):
    async def run():
        async with app(live_provider="fake:fixture", grounder="") as (ws, session):
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)
            await session.live.backend.close()  # the realtime model drops the session
            state = await until(ws, "live.state", on=False)
            assert state["code"] == "live_closed"
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)

    asyncio.run(run())


def test_a_live_stream_that_breaks_says_so_and_can_start_again(app):
    async def run():
        async with app(live_provider="fake:fixture", grounder="") as (ws, session):
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)
            await session.live.backend.q.put(None)  # not an event: reading the stream raises
            assert (await until(ws, "live.state", on=False))["code"] == "live_closed"
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)

    asyncio.run(run())


def test_live_that_cannot_be_set_up_says_so(app, monkeypatch):
    def no_checker(*_):
        raise ValueError("decider 'x' is not available in this build")

    async def run():
        async with app(live_provider="fake:fixture", grounder="") as (ws, session):
            monkeypatch.setattr("openskydive.server.session.get_decider", no_checker)
            await send(ws, "live.start")
            assert (await until(ws, "live.state", on=False))["code"] == "live_failed"
            await until(ws, "error", code="live_failed")
            assert session.live is None

    asyncio.run(run())


def test_the_mic_after_the_model_hung_up_is_not_the_next_request(app):
    async def run():
        async with app(Planner(forever=True), live_provider="fake:fixture", grounder="", stt="fake:hello") as (ws, session):
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)
            await session.live.backend.close()
            await until(ws, "live.state", on=False)
            await ws.send(HEADER.pack(2, 0, 1) + bytes(160))  # still on its way when Live ended
            await send(ws, "live.stop")  # the app has closed its mic
            await send(ws, "input.audio.end")
            await until(ws, "error", code="no_speech")

    asyncio.run(run())


def test_an_app_that_never_says_its_mic_closed_can_still_be_spoken_to(app, monkeypatch):
    """An older app sends no `live.stop` after the model hangs up. Once the tail
    of what was said to Live has had time to arrive, its audio counts again."""
    monkeypatch.setattr("openskydive.server.session.LIVE_TAIL_S", 0.0)

    async def run():
        async with app(Planner(forever=True), live_provider="fake:fixture", grounder="", stt="fake:hello") as (ws, session):
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)
            await session.live.backend.close()
            await until(ws, "live.state", on=False)
            await ws.send(HEADER.pack(2, 0, 1) + bytes(160))
            await send(ws, "input.audio.end")
            await until(ws, "task.updated", state="active")

    asyncio.run(run())


def test_a_live_step_is_checked_against_what_the_user_asked_for(app):
    async def run():
        async with app(mode="dry-run", live_provider="fake:fixture", grounder="") as (ws, session):
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)
            session.live.user_text = "把这封邮件发出去"
            act = asyncio.create_task(session.live.tool_act(["press return"]))
            checked = await until(ws, "computer.safety.finished")
            act.cancel()
            await asyncio.gather(act, return_exceptions=True)
            assert checked["outcome"] == "confirm" and checked["reason_code"] == "risk"

    asyncio.run(run())


def test_a_vendors_words_do_not_reach_the_live_model(app):
    async def broken(**_):
        raise ProviderError("HTTP 500 from host: the vendor's own words")

    async def run():
        async with app(live_provider="fake:fixture", grounder="") as (ws, session):
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)
            agent = session.live
            agent.tool_check = broken
            await agent._tool(LiveEvent("tool_call", name="check", call_id="1"))
            return agent.backend.results[-1][1]

    result = asyncio.run(run())
    assert result["ok"] is False and "own words" not in json.dumps(result)


def test_hanging_up_during_live_still_cleans_up(app, caplog):
    async def run():
        async with app(live_provider="fake:fixture", grounder="") as (ws, session):
            await send(ws, "live.start")
            await until(ws, "live.state", on=True)
        await asyncio.sleep(0.05)
        return session

    session = asyncio.run(run())
    assert session.live is None
    assert not [r for r in caplog.records if r.levelname == "ERROR"]


def test_the_app_has_its_own_words_for_every_code():
    """The brain sends codes; the sentences live in the app (ErrorCopy.swift)."""
    from pathlib import Path

    from openskydive.server.failures import MESSAGES

    copy = (Path(__file__).parent.parent / "app/Sources/OpenSkydiveCore/ErrorCopy.swift").read_text()
    missing = [code for code in MESSAGES if f'case "{code}"' not in copy]
    assert not missing
