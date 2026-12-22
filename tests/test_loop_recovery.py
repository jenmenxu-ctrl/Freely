"""Tests for systemic search-spin loop guards and prompt honesty/verification rules."""

from __future__ import annotations

import asyncio
from unittest.mock import MagicMock
from freely.act.executor import ExecResult
from freely.brain.loop import Brain, BrainConfig, _site_search_key
from freely.brain.prompt import system_prompt
from freely.clock import ActionTiming, SessionClock
from freely.commands import parse_line
from freely.safety.gate import Verdict
from freely.safety.killswitch import KillSwitch
from freely.types import Frame


class _StubExec:
    def __init__(self) -> None:
        self.calls: list[str] = []
        self.killswitch = KillSwitch()

    async def execute(self, cmd, frame):
        self.calls.append(cmd.as_written)
        return ExecResult(cmd, events=[], error=None)

    def release_all(self):
        return []


def _dummy_brain(exec_stub: _StubExec) -> Brain:
    cfg = BrainConfig(background=True, max_turns=4)
    gate = MagicMock()
    gate.assess = _always_allow
    gate.finalize = _pass_verdict
    return Brain(
        provider=MagicMock(),
        decider=None,
        ring=MagicMock(),
        executor=exec_stub,
        gate=gate,
        clock=SessionClock(),
        config=cfg,
    )


async def _always_allow(cmd, frame, context="", **kwargs):
    return Verdict("allow", "ok")


async def _pass_verdict(cmd, verdict):
    return verdict


def test_site_search_key_classifies_site_search_vs_general_engines() -> None:
    assert _site_search_key("https://x.com/search?q=from%3Aelonmusk&f=live") == "x.com/search"
    assert _site_search_key("https://search.bilibili.com/all?keyword=test") == "search.bilibili.com/all"
    assert _site_search_key("https://www.google.com/search?q=elon+musk+first+tweet") is None
    assert _site_search_key("https://www.bing.com/search?q=test") is None
    assert _site_search_key("https://x.com/elonmusk") is None


def test_macos_prompt_includes_fact_verification_and_honesty_rules() -> None:
    prompt = system_prompt(app_client=True, platform="macos")
    assert "NEVER guess dates, IDs, or exact site-search parameters from memory" in prompt
    assert "general web search FIRST" in prompt
    assert "Visual honesty before done" in prompt
    assert "NEVER brute-force scroll an infinite feed" in prompt


def test_loop_guards_dedupe_same_turn_app_and_warn_on_repeated_site_searches() -> None:
    exec_stub = _StubExec()
    brain = _dummy_brain(exec_stub)
    brain.task = "test"
    frame = Frame(b"\xff\xd8jpeg", 1280, 720, 0.0)

    def timing_for(cmd, i):
        return ActionTiming(turn=1, index=i, command=cmd.raw)

    async def run_case() -> None:
        cmd1 = parse_line('open "Safari"', width=1280, height=720)
        cmd2 = parse_line('open "Safari"', width=1280, height=720)
        await brain._dispatch(cmd1, timing_for(cmd1, 1), frame)
        await brain._dispatch(cmd2, timing_for(cmd2, 2), frame)
        assert exec_stub.calls == ['open "Safari"']
        assert any("already called open" in fb for fb in brain.feedback)

        brain.feedback.clear()
        s1 = parse_line('open "https://x.com/search?q=from%3Aelonmusk%20until%3A2009-06-06"', width=1280, height=720)
        s2 = parse_line('open "https://x.com/search?q=from%3Aelonmusk%20until%3A2009-06-07"', width=1280, height=720)
        await brain._dispatch(s1, timing_for(s1, 3), frame)
        assert not any("general web search" in fb for fb in brain.feedback)
        await brain._dispatch(s2, timing_for(s2, 4), frame)
        assert any("general web search" in fb for fb in brain.feedback)

    asyncio.run(run_case())


def test_refused_streak_stops_after_three_turns() -> None:
    from freely.brain.loop import REFUSED_STUCK, RunResult

    exec_stub = _StubExec()
    brain = _dummy_brain(exec_stub)
    res = RunResult(status="running")

    for expected_stop in (False, False, True):
        brain._turn_actions = []
        brain._refused_turn = True
        assert brain._after_repeat(changes0=None, result=res) is expected_stop

    assert res.status == "stuck"
    assert (res.error or "").startswith(REFUSED_STUCK)
