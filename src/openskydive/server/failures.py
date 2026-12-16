"""Why a task or a request failed, as a fixed code.

The app owns the words: it shows its own sentence for each code, in the
user's language. `MESSAGES` is a plain English line for logs and for clients
without their own copy. What a vendor wrote in its error never leaves this
machine; it goes to `Session.last_error` and the local log only.
"""

import re

MESSAGES = {
    # the model
    "model_key": "The model has no API key",
    "model_auth": "The model rejected the API key",
    "model_credit": "The model account is out of credit",
    "model_not_found": "The model name was not found",
    "model_rate_limit": "The model is rate limited",
    "model_unreachable": "The model could not be reached",
    # how a task ended
    "max_turns": "Stopped at the step limit before finishing",
    "timeout": "Stopped at the time limit before finishing",
    "unverified": "Finished, but the result could not be confirmed",
    "stopped": "The task was stopped",
    "blocked": "A safety rule blocked a step",
    "declined": "A step was not allowed",
    "step_failed": "A step could not be carried out",
    "no_frame": "No picture of the screen arrived",
    "task": "The task failed",
    # requests the session refuses
    "busy": "Another task is still running",
    "bad_event": "Invalid event",
    "dry_run_only": "The Demo model is scripted and runs in dry-run only",
    # voice and live
    "stt_key": "Speech-to-text has no working API key",
    "audio": "Speech could not be turned into text",
    "no_speech": "No words were heard",
    "live_key": "The live model has no API key",
    "live_failed": "The live session could not start",
    "live_closed": "The live model ended the session",
}

HTTP_STATUS = re.compile(r"\bHTTP (\d{3})\b")
NO_KEY = re.compile(r"^(\w+: )?no .*API key|^KeyError: '\w+_API_KEY'")
BY_STATUS = {401: "auth", 403: "auth", 402: "credit", 404: "not_found", 429: "rate_limit"}
SERVER_ERRORS = 500
# httpx exception names for "the request never got an answer"
NETWORK = ("Connect", "ReadTimeout", "ReadError", "WriteTimeout", "WriteError", "PoolTimeout", "RemoteProtocolError")


class SessionError(ValueError):
    """A request the session refuses, with a code from MESSAGES."""

    def __init__(self, code: str, message: str = ""):
        default = MESSAGES[code]  # a code missing here is a bug: `fail` and the app's copy go by this table
        super().__init__(message or default)
        self.code = code


def describe(exc: BaseException) -> str:
    return f"{type(exc).__name__}: {exc}"[:300]


def vendor_failure(error: str) -> str:
    """Which of key | auth | credit | not_found | rate_limit | unreachable a
    vendor error is ("ProviderError: HTTP 401 from host: ..."), or ""."""
    if m := HTTP_STATUS.search(error):
        status = int(m.group(1))
        return BY_STATUS.get(status, "unreachable" if status >= SERVER_ERRORS else "")
    if NO_KEY.search(error):
        return "key"
    return "unreachable" if error.startswith(NETWORK) else ""


def run_failure(status: str, error: str = "") -> str:
    """Code for a task that did not end `done` (brain.RunResult status and error)."""
    if status != "error":
        return status if status in MESSAGES else "task"
    if error.startswith("no frames captured"):
        return "no_frame"
    kind = vendor_failure(error)
    return f"model_{kind}" if kind else "task"


def crash_failure(exc: Exception) -> str:
    """Code for an exception that ended a task outside the brain's own loop."""
    if isinstance(exc, TimeoutError):
        return "timeout"
    if isinstance(exc, SessionError):
        return exc.code
    return run_failure("error", describe(exc))


def speech_failure(exc: Exception) -> str:
    return "stt_key" if vendor_failure(describe(exc)) in ("key", "auth") else "audio"


def live_failure(exc: Exception) -> str:
    return "live_key" if vendor_failure(describe(exc)) in ("key", "auth") else "live_failed"
