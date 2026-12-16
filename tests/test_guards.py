"""Regression tests for URL deduplication, unsolicited refresh guard, and WeChat recipient guard."""

import asyncio
import json

from freefall.act.executor import Executor
from freefall.act.quartz import DryRunBackend
from freefall.brain import Brain, BrainConfig
from freefall.capture.ring import FrameRing
from freefall.clock import SessionClock
from freefall.config import Config
from freefall.decide.fake import FakeDecider
from freefall.providers.fake import FakeProvider
from freefall.safety.gate import SafetyGate
from freefall.safety.killswitch import KillSwitch
from freefall.server import Hub
from freefall.commands import Rejected, parse_all, parse_line
from freefall.server.dispatch import (
    extract_wechat_target,
    is_text_only_moments_task,
    validate_copy_file_path,
    wechat_recipient_mismatch,
)
from freefall.types import DisplayGeometry, Frame
from tests.brain_host import as_brain_host
from tests.test_server import ack, frame, send, until
from tests.ws_test_server import socket_dir, ws_connection

DISPLAY = DisplayGeometry(1, 0, 0, 1512, 982, 2.0)


def _make_brain(script, decider=None, **cfg):
    clock = SessionClock()
    ring = FrameRing()
    ring.push(Frame(b"\xff\xd8jpeg", 1280, 831, clock.now(), display=DISPLAY))
    backend = DryRunBackend()
    ks = KillSwitch()
    provider = FakeProvider(script=script, chunk=64, delay_s=0.0)
    decider = decider or FakeDecider({"risk": 0, "step_done": 0.9})
    brain = Brain(
        provider=provider,
        decider=decider,
        ring=ring,
        executor=Executor(backend, clock, ks),
        gate=SafetyGate(decider, platform=cfg.get("platform")),
        clock=clock,
        killswitch=ks,
        config=BrainConfig(**{"max_turns": 4, "verify_done": False, **cfg}),
        printer=lambda msg: None,
    )
    return brain, provider, backend


def test_duplicate_url_open_blocked():
    scripts = [
        'open "https://x.com/elonmusk"\n',
        'open "https://x.com/elonmusk/"\ndone "ok"\n',
    ]
    brain, _, _ = _make_brain(scripts)
    result = asyncio.run(brain.run("打开推特看马斯克主页"))
    assert result.status == "done"
    ran_opens = [c for c in brain.confirmed if c.startswith('open "https://x.com/elonmusk') and "skipped:" not in c]
    assert len(ran_opens) == 1
    assert any("already opened in this run" in c for c in brain.confirmed)


def test_unsolicited_cmd_r_blocked_unless_asked():
    scripts = [
        'open "https://x.com/elonmusk"\n',
        'press cmd+r\ndone "ok"\n',
    ]
    brain, _, backend = _make_brain(scripts)
    result = asyncio.run(brain.run("打开马斯克主页"))
    assert result.status == "done"
    assert not any(e.kind == "key_down" and e.key == "r" for e in backend.posted)
    assert any("page already opened" in c for c in brain.confirmed)


def test_explicit_refresh_allowed():
    scripts = [
        'open "https://x.com/elonmusk"\n',
        'press cmd+r\ndone "ok"\n',
    ]
    brain, _, backend = _make_brain(scripts)
    result = asyncio.run(brain.run("打开马斯克主页并刷新一下"))
    assert result.status == "done"
    assert any(e.kind == "key_down" and e.key == "r" for e in backend.posted)


def test_extract_wechat_target_and_mismatch():
    assert extract_wechat_target("给晓明同学发送消息，微信里的，说我想你了。") == "晓明同学"
    assert extract_wechat_target("打开微信。给小明同学发送短信说我想你了。") == "小明同学"
    assert extract_wechat_target("给小铭同学发送消息说我想你了。") == "小铭同学"
    assert extract_wechat_target("给我的小号发桌面上的录屏") is None
    assert extract_wechat_target("给小号发文件") is None

    wc_wrong = {
        "chat_header": "张总",
        "search_box": {"x": 150, "y": 40},
        "input_box": {"x": 600, "y": 600},
        "contacts": [
            {"name": "张总", "x": 150, "y": 120, "selected": True},
            {"name": "小明同学", "x": 150, "y": 210},
        ],
    }
    msg = wechat_recipient_mismatch("给晓明同学发送消息说我想你了", wc_wrong)
    assert msg is not None and "张总" in msg and "小明同学" in msg

    wc_right = {
        "chat_header": "小明同学",
        "search_box": {"x": 150, "y": 40},
        "input_box": {"x": 600, "y": 600},
        "contacts": [
            {"name": "小明同学", "x": 150, "y": 210, "selected": True},
        ],
    }
    assert wechat_recipient_mismatch("给小铭同学发送消息说我想你了", wc_right) is None
    assert wechat_recipient_mismatch("给晓明同学发送消息说我想你了", wc_right) is None


def test_copy_file_parsing_and_allowlist(tmp_path):
    from pathlib import Path

    cmd = parse_line('copy "/Users/demo/Desktop/test.mov"')
    assert cmd is not None and cmd.verb == "copy_file"
    assert cmd.args["path"] == "/Users/demo/Desktop/test.mov"
    assert validate_copy_file_path("~/.ssh/id_rsa") is None
    assert validate_copy_file_path("/etc/passwd") is None
    desktop = Path.home() / "Desktop"
    if desktop.is_dir():
        real_files = [p for p in desktop.iterdir() if p.is_file() and not p.name.startswith(".")]
        if real_files:
            assert validate_copy_file_path(str(real_files[0])) == str(real_files[0].resolve())


def test_server_wechat_same_turn_and_wrong_header_blocked(monkeypatch):
    as_brain_host(monkeypatch, "macos")
    scripts = [
        'open "WeChat"\nclick 600 600\ntype "我想你了"\npress return\n',
        'click 600 600\ntype "我想你了"\npress return\n',
        'done "stopped"\n',
    ]
    provider = FakeProvider(script=scripts, chunk=64, delay_s=0.0)
    monkeypatch.setattr("freefall.server.session.get_provider", lambda *_: provider)

    async def go():
        hub = Hub(Config(provider="ollama:test", decider="fake", stt="fake:search"))
        with socket_dir() as tmp:
            async with ws_connection(hub.websocket, tmp + "/ws") as ws:
                await send(ws, "session.create", mode="background", modes=["dry-run", "background", "drive"])
                await until(ws, "session.created")
                await until(ws, "computer.label.updated", label="Listening")
                await ws.send(frame())
                await send(ws, "media.frame.meta", seq=17, display=7)
                s = next(iter(hub.sessions))
                await s.ring.wait_first()
                await send(
                    ws,
                    "client.state",
                    wechat_ui={
                        "chat_header": "王总",
                        "search_box": {"x": 150, "y": 40},
                        "input_box": {"x": 600, "y": 600},
                        "send_button": {"x": 750, "y": 680},
                        "contacts": [{"name": "小明同学", "x": 150, "y": 210}],
                    },
                )
                await send(ws, "input.text.append", text="给晓明同学发送消息说我想你了")
                c1 = (await until(ws, "computer.commands"))["cmds"][0]
                assert c1["line"] == 'open "WeChat"'
                await ack(ws, c1)
                await asyncio.sleep(0.05)
                await ws.send(frame(18, "red"))
                await asyncio.sleep(0.45)
                await ws.send(frame(19, "blue"))
                c2 = (await until(ws, "computer.commands"))["cmds"][0]
                assert c2["line"] == 'done "stopped"'
                await ack(ws, c2)
                await asyncio.sleep(0.05)
                await ws.send(frame(20, "green"))
                await until(ws, "task.updated", state="done")
                assert len(s.acted) == 1
                assert s.acted[0][2] == 'open "WeChat"'

    asyncio.run(go())


def test_long_press_and_moments_helpers():
    c = parse_line("long_press 500 300")
    assert c is not None and c.verb == "long_press"
    assert c.args == {"x": 500, "y": 300, "ms": 2200}

    c2 = parse_line("longpress 500 300 2500")
    assert c2 is not None and c2.verb == "long_press" and c2.args["ms"] == 2500

    bad = parse_line("long_press 500 300 50")
    assert isinstance(bad, Rejected)

    scaled = parse_all("long_press 500 500", width=1280, height=720, space="norm1000")[0]
    assert scaled.raw == "long_press 640 360 2200"

    assert is_text_only_moments_task("给我微信朋友圈发送一段话，天哪。")
    assert is_text_only_moments_task("帮我发一个朋友圈，只发文案：天哪")
    assert not is_text_only_moments_task("发一条旅游图片到朋友圈")
    assert extract_wechat_target("给我微信朋友圈发送一段话，天哪。") is None


def test_server_moments_camera_click_upgrades_to_long_press(monkeypatch):
    as_brain_host(monkeypatch, "macos")
    scripts = [
        'open "WeChat"\n',
        'click 119 3\n',
        'done "ok"\n',
    ]
    provider = FakeProvider(script=scripts, chunk=64, delay_s=0.0)
    monkeypatch.setattr("freefall.server.session.get_provider", lambda *_: provider)

    async def go():
        hub = Hub(Config(provider="ollama:test", decider="fake", stt="fake:search"))
        with socket_dir() as tmp:
            async with ws_connection(hub.websocket, tmp + "/ws") as ws:
                await send(ws, "session.create", mode="background", modes=["dry-run", "background", "drive"])
                await until(ws, "session.created")
                await until(ws, "computer.label.updated", label="Listening")
                await ws.send(frame())
                await send(ws, "media.frame.meta", seq=17, display=7)
                s = next(iter(hub.sessions))
                await s.ring.wait_first()
                await send(
                    ws,
                    "client.state",
                    wechat_ui={"moments_camera_button": {"x": 930, "y": 35}},
                )
                await send(ws, "input.text.append", text="给我微信朋友圈发送一段话，天哪。")
                c1 = (await until(ws, "computer.commands"))["cmds"][0]
                assert c1["line"] == 'open "WeChat"'
                await ack(ws, c1)
                await asyncio.sleep(0.05)
                await ws.send(frame(18, "red"))
                c2 = (await until(ws, "computer.commands"))["cmds"][0]
                assert c2["line"] == "long_press 119 3 2200"
                await ack(ws, c2)
                await asyncio.sleep(0.05)
                await ws.send(frame(19, "blue"))
                c3 = (await until(ws, "computer.commands"))["cmds"][0]
                assert c3["line"] == 'done "ok"'
                await ack(ws, c3)
                await asyncio.sleep(0.05)
                await ws.send(frame(20, "green"))
                await until(ws, "task.updated", state="done")
                assert s.acted[1][2] == "long_press 119 3 2200"

    asyncio.run(go())
