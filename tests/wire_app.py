"""One connected app over real WebSocket frames on a unix socket, for the
wire tests. The planner and the checker are stand-ins, so nothing leaves the
machine.
"""
import asyncio
import json
from contextlib import asynccontextmanager
from io import BytesIO
from tempfile import TemporaryDirectory

import pytest
from PIL import Image
from websockets.asyncio.client import unix_connect
from websockets.asyncio.server import unix_serve

from openskydive.config import Config
from openskydive.providers.fake import FakeProvider
from openskydive.server import Hub
from openskydive.server.session import HEADER

KEY_ENVS = ["OPENAI_API_KEY", "ANTHROPIC_API_KEY", "CLAUDE_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY",
            "OPENROUTER_API_KEY", "DASHSCOPE_API_KEY"]
REAL_MODEL = "openrouter:some/model"  # not scripted, so it may act outside dry-run


def frame(seq=17):
    buf = BytesIO()
    Image.new("RGB", (128, 96), "white").save(buf, "JPEG")
    return HEADER.pack(1, 0.5, seq) + buf.getvalue()


async def send(ws, kind, **data):
    await ws.send(json.dumps(dict(type=kind, data=data)))


async def until(ws, kind, **fields):
    """Next `kind` event. A command sent to the app before it is a failure."""
    async with asyncio.timeout(3):
        while True:
            event = json.loads(await ws.recv())
            if event["type"] == kind and fields.items() <= event["data"].items():
                return event["data"]
            assert event["type"] != "computer.commands", event


async def ack(ws, commands):
    for c in commands["cmds"]:
        await send(ws, "computer.command.results", results=[dict(cmd_id=c["cmd_id"], at=1, ok=True)])


class Planner(FakeProvider):
    """Writes the given lines, or fails the way a real model does."""

    def __init__(self, *lines, fails=None, forever=False):
        super().__init__()
        self.lines, self.fails, self.forever = lines, fails, forever

    async def stream(self, *a, **kw):
        if self.fails is not None:
            raise self.fails
        for line in self.lines:
            yield line
        if self.forever:
            await asyncio.Event().wait()


class DeadChecker:
    name = "dead"

    async def decide(self, questions, **kw):
        raise RuntimeError("model down")


@pytest.fixture
def app(monkeypatch):
    """app(planner, ...) -> (ws, session): one connected app with a first frame."""
    for name in KEY_ENVS:
        monkeypatch.delenv(name, raising=False)

    @asynccontextmanager
    async def connect(planner=None, mode="background", checker=None, **cfg):
        if planner is not None:
            monkeypatch.setattr("openskydive.server.session.get_provider", lambda *_: planner)
        if checker is not None:
            monkeypatch.setattr("openskydive.server.session.get_decider", lambda *_: checker)
        hub = Hub(Config(**{"provider": REAL_MODEL, **cfg}))
        with TemporaryDirectory(dir="/tmp") as tmp:
            async with (
                unix_serve(hub.websocket, tmp + "/ws"),
                unix_connect(tmp + "/ws", uri="ws://localhost/v1/session") as ws,
            ):
                await send(ws, "session.create", mode=mode, modes=["dry-run", "background", "drive"])
                await until(ws, "session.created")
                await ws.send(frame())
                await send(ws, "media.frame.meta", seq=17, display=7)
                session = next(iter(hub.sessions))
                await session.ring.wait_first()
                yield ws, session

    return connect
