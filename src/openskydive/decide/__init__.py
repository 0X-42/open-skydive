"""Decider registry.

Specs:
  auto                           follow the planner (default): the vendor the
                                 user picked also checks risk, and nobody else
  local                          offline heuristics (no network)
  openai:gpt-6-luna              OpenAI Decisions API
  structured:<provider spec>     JSON answers from any provider, e.g.
                                 structured:openrouter:google/gemini-2.5-flash
  jev[:<model>]                  TypeSafe Jev (optional)
"""
from __future__ import annotations

import importlib

from ..config import Config, split_spec
from ..providers import instantiate
from .base import Answer, Decider, Question

__all__ = ["get_decider", "effective_decider", "has_key", "Answer", "Decider", "Question", "DECIDERS"]

DECIDERS: dict[str, str] = {
    "local": "local",
    "heuristic": "local",
    "none": "local",
    "fake": "fake",
    "openai": "openai_decisions",
    "openai-decisions": "openai_decisions",
    "decisions": "openai_decisions",
    "structured": "structured",
    "jev": "jev",
    "typesafe": "jev",
}


AUTO = "auto"
OFFLINE = "local"
OPENAI_CHECKER = "openai:gpt-6-luna"
# Planner vendors that already talk to OpenAI with the OpenAI key.
OPENAI_PLANNERS = {"openai", "openai-responses", "openai-realtime", "realtime"}
# Planner vendors whose chat model can answer the questions itself. Servers on
# this machine are left out on purpose: the check would wait behind the planner
# on the same hardware and run out of time. Name one as the decider to try it.
CHAT_PLANNERS = {"anthropic", "claude", "gemini", "google", "openrouter"}
# Specs that run without an API key.
KEYLESS = {AUTO, "local", "heuristic", "none", "fake", "ollama", "lmstudio", "vllm", "openai-compatible"}
# vendor or decider name -> the vendor whose key it uses
KEY_VENDOR = {
    "openai-decisions": "openai", "decisions": "openai", "openai-responses": "openai",
    "openai-realtime": "openai", "realtime": "openai", "jev": "typesafe", "claude": "anthropic",
    "google": "gemini", "gemini-live": "gemini", "gemini-computer-use": "gemini",
}


def has_key(config: Config, spec: str) -> bool:
    """Can this provider or decider spec run with the keys in the environment?"""
    vendor, rest = split_spec(spec)
    if vendor == "structured":
        return has_key(config, rest)
    return vendor in KEYLESS or config.api_key(KEY_VENDOR.get(vendor, vendor)) is not None


def _follow(planner: str) -> str:
    vendor, model = split_spec(planner)
    if vendor in OPENAI_PLANNERS:
        return OPENAI_CHECKER
    if vendor in CHAT_PLANNERS and model:
        return f"structured:{vendor}:{model}"
    return OFFLINE


def effective_decider(config: Config, provider: str | None = None, decider: str | None = None) -> str:
    """The decider a task planned by `provider` (default: the configured one)
    really gets. A risk check carries a screenshot, so `auto` sends it to the
    vendor the user picked for tasks and to no other (in Live, too: the steps
    Live makes itself are checked by the task model, not by the live model).
    A decider without its key is the offline rules, never an error and never
    a different vendor.
    `decider` is what one task asked for: used as written, except that `auto`
    follows that task's own provider like the configured `auto` does."""
    if decider and split_spec(decider)[0] != AUTO:
        return decider
    spec = config.decider
    if split_spec(spec)[0] == AUTO:
        spec = _follow(provider or config.provider)
    return spec if has_key(config, spec) else OFFLINE


def get_decider(spec: str, config: Config | None = None) -> Decider:
    config = config or Config()
    kind, rest = split_spec(spec)
    if kind == AUTO:
        kind, rest = split_spec(effective_decider(config))
    mod_name = DECIDERS.get(kind)
    if mod_name is None:
        raise ValueError(f"unknown decider {kind!r}; known: {', '.join(sorted(DECIDERS))}")
    try:
        module = importlib.import_module(f"{__name__}.{mod_name}")
    except ModuleNotFoundError as exc:
        raise ValueError(f"decider {kind!r} is not available in this build ({exc.name})") from exc
    return instantiate(module, "Decider", rest, config)
