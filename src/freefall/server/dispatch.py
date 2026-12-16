"""Per-run bridge from the streaming planner to an acknowledging client."""

import asyncio
import base64
import json
import math
import re
import uuid
from collections import Counter
from contextlib import suppress
from io import BytesIO
from pathlib import Path

from PIL import Image
from .. import draw
from ..act.quartz import DryRunBackend
from ..act.executor import Executor, ExecResult
from ..brain.loop import Brain
from ..clock import ActionTiming
from ..commands import (
    COORD_VERBS,
    DEFAULT_LONG_PRESS_MS,
    ELEMENT_REF_VERBS,
    GUIDE_VERBS,
    MUTATING,
    Command,
    describe_command,
    grid_to_px,
    parse_line,
)
from ..elements import _clean_text
from ..safety.gate import MODIFIER_KEYS, SafetyGate, Verdict
from ..tasks.routines import Recording


def target(cmd, frame):
    if cmd.verb in ELEMENT_REF_VERBS:
        el = cmd.args["element"]
        return dict(x=el["x"] + el["w"] // 2, y=el["y"] + el["h"] // 2, display=frame.meta.get("display", 0))
    if cmd.verb not in COORD_VERBS:
        return None
    a = cmd.args
    return dict(
        x=a.get("x", a.get("x1")),
        y=a.get("y", a.get("y1")),
        display=frame.meta.get("display", 0),
    )


CLIPBOARD_NOTICE = "I copied a picture to your clipboard. It replaced what you had copied before."


def crop_png(frame, a):
    """`copy X Y W H`: that region of `frame` as a base64 PNG with its size,
    clipped to the frame, or None when nothing of it is inside."""
    try:
        img = Image.open(BytesIO(frame.jpeg))
        box = (max(0, a["x"]), max(0, a["y"]), min(img.width, a["x"] + a["w"]), min(img.height, a["y"] + a["h"]))
        if box[2] - box[0] < 2 or box[3] - box[1] < 2:
            return None
        crop = img.crop(box).convert("RGB")
        buf = BytesIO()
        crop.save(buf, "PNG")
    except Exception:
        return None
    return dict(png=base64.b64encode(buf.getvalue()).decode("ascii"), width=crop.width, height=crop.height)


def stale(cmd, frame, latest, now, *, max_age: float = 1.5):
    if cmd.verb in ELEMENT_REF_VERBS:
        return False  # the client re-reads the element itself before acting
    point = target(cmd, frame)
    if not point or latest is frame or now - frame.t <= max_age:
        return False
    if (frame.width, frame.height, frame.meta.get("display")) != (
        latest.width,
        latest.height,
        latest.meta.get("display"),
    ):
        return True
    if frame.jpeg == latest.jpeg:
        return False
    x, y = point["x"], point["y"]
    u, v = cmd.args.get("x2", x), cmd.args.get("y2", y)
    box = (min(x, u) - 8, min(y, v) - 8, max(x, u) + 9, max(y, v) + 9)

    def pixels(f):
        with Image.open(BytesIO(f.jpeg)) as im:
            return im.crop(box).tobytes()

    return pixels(frame) != pixels(latest)


class WireGate(SafetyGate):
    def __init__(self, session, decider):
        self.s = session
        cfg = session.cfg
        live = session.mode != "dry-run"
        super().__init__(
            decider,
            live=live,
            confirm=self.ask,
            threshold=cfg.risk_threshold,
            timeout_s=cfg.risk_timeout_s,
            # risk_check = "off" only applies to dry runs. In background and
            # drive mode, sends, deletes, purchases, payments and credentials
            # are always risk-checked, whatever the config file says; they ask
            # first unless the user turned confirmations off in the app.
            mode=cfg.risk_check if not live else "mutating",
            confirmations=getattr(session, "confirmations", True),
            platform=getattr(session, "platform", None),
            fast_path=cfg.risk_fast_path,
        )

        self.held = session.held

    def reported_held(self) -> set[str]:
        """Keys the client says are down (client.state `held`), named as the
        gate names them (mouse_left is the mouse). A report the gate cannot
        read counts as every modifier held."""
        names = self.s.state.get("held") or []
        if not isinstance(names, list) or not all(isinstance(k, str) for k in names):
            return set(MODIFIER_KEYS)
        return {"mouse" if k.startswith("mouse") else k for k in names}

    # The gate's own held set holds only keys it approved; the client
    # reports what is really down. After a desync (a reconnect with cmd
    # still down, the set cleared on Paused or Listening) either can miss a
    # key, so a key either one holds counts: `press delete` under a reported
    # cmd asks like `press cmd+delete`.
    def held_keys(self, held=()):
        return super().held_keys(set(held) | self.reported_held())

    def mouse_held(self, held=()):
        return super().mouse_held(set(held) | self.reported_held())

    async def ask(self, cmd, verdict):
        s = self.s
        key = uuid.uuid4().hex
        await s.label("Waiting for you")
        # A floor on the target names what the line lands on: `press space
        # (button "Delete selected")`, `press #2 (button "OK" in dialog ...)`.
        target = (
            verdict.reason.removeprefix("target is ")
            if verdict.reason.startswith("target is ")
            else (verdict.reason if verdict.reason.startswith("the focused element") else "")
        )
        what = f"{cmd.raw} ({target})" if target else describe_command(cmd)
        approved = await s.request(
            key,
            "confirm.request",
            60,
            confirm_id=key,
            cmd_id=s.cmd_id,
            summary=what + (" (held: " + ", ".join(sorted(self.held)) + ")" if self.held else ""),
            countdown_s=60,
        )
        await s.label("Working")
        return approved is True

    async def finalize(self, cmd, v):
        v = self.ordered_verdict(cmd, v)
        s = self.s
        await s.emit(
            "computer.safety.finished",
            cmd_id=s.cmd_id,
            outcome="block" if v.action == "deny" else v.action,
            risk=v.risk,
            reason=v.reason,
        )
        return await super().finalize(cmd, v)


class DryRunOnly(ValueError):
    """A scripted (fake:) planner asked to act outside dry-run."""

    MESSAGE = (
        "The Demo model is scripted and runs in dry-run only. "
        "Switch to Dry-run, or pick a real model for Background or Drive."
    )

    def __init__(self, message: str = MESSAGE):
        super().__init__(message)


# How the apps name each keyed vendor (Settings > Models).
VENDOR_NAMES = {
    "openrouter": "OpenRouter",
    "openai": "OpenAI",
    "anthropic": "Anthropic",
    "gemini": "Gemini",
    "deepseek": "DeepSeek",
    "vercel": "Vercel AI Gateway",
    "typesafe": "Typesafe",
}


class MissingKey(ValueError):
    """The chosen model needs an API key that is not set (code `missing_key`).

    The message leads with "No key for <provider>." so it survives the Mac
    overlay's 40 characters."""

    def __init__(self, vendor: str, env: str):
        self.vendor, self.env = vendor, env
        name = VENDOR_NAMES.get(vendor, vendor)
        super().__init__(f"No key for {name}. Add it in Settings > Models, or set {env}.")


SCRIPTED_VENDORS = {"fake"}


def scripted(spec: str | None) -> bool:
    """True for providers that replay a fixed script instead of looking at the screen."""
    return (spec or "").partition(":")[0].strip().lower() in SCRIPTED_VENDORS


class WireSink(Executor):
    def __init__(self, session, scripted=False):
        super().__init__(DryRunBackend(), session.clock)
        self.s = session
        # Set when a scripted planner drives this sink: its lines never leave dry-run.
        self.scripted = scripted
        self.clipboard_said = False

    async def execute(self, cmd, frame):
        s = self.s
        if self.scripted and not s.scripted_ok(s.mode):
            return ExecResult(cmd, error="dry_run_only")
        if s.mode == "guide" and cmd.verb not in GUIDE_VERBS:
            # The brain refuses these first; this holds even if a caller skips it.
            return ExecResult(cmd, error="guide_mode: Guide never acts")
        if cmd.verb == "say":
            await s.emit("say", text=cmd.args["text"])
        if cmd.verb == "task":
            await s.publish_tasks()
        if s.local:
            s.sent_cmd_id = s.cmd_id  # runs here, in the brain: not withdrawn
            res = await super().execute(cmd, frame)
            if cmd.verb == "scroll" and res.error is None:
                s.last_scroll = (s.clock.now(), cmd.args["dx"], cmd.args["dy"])
            return res
        s.validate_mode(s.mode)
        if stale(cmd, frame, s.ring.newest(), s.clock.now(), max_age=20.0):
            return ExecResult(cmd, error="stale_target")
        if cmd.verb == "inspect":
            await s.emit("ink.draw", shape="rect", params=cmd.args, color="#4285ff", ttl_ms=1200)
        item = dict(
            cmd_id=s.cmd_id,
            line=cmd.raw,
            seq=frame.seq,
            frame_seq=frame.seq,
            mode=s.mode,
        )
        if point := target(cmd, frame):
            item["target"] = point
        if cmd.verb == "copy":
            # The picture is cut from the frame the model looked at, so it is
            # exactly what it asked for and nothing the client did not send.
            image = crop_png(frame, cmd.args)
            if image is None:
                return ExecResult(cmd, error="bad_command: nothing to copy in that region")
            item["image"] = image
        if cmd.verb == "copy_file":
            resolved = validate_copy_file_path(cmd.args.get("path", ""))
            if resolved is None:
                return ExecResult(cmd, error="forbidden_or_missing_file")
            item["file_path"] = resolved
        if cmd.verb in ELEMENT_REF_VERBS:
            if cmd.args.get("table") is None:
                return ExecResult(cmd, error="no element table")
            # The client resolves #N in this table and re-reads the element.
            item["element"] = dict(table=cmd.args["table"], n=cmd.args["el"])
            if cmd.args.get("ax_only"):
                # The line took the gate's fast path: no click or keys at the
                # element's centre if AX focus fails (ax_focus_failed).
                item["ax_only"] = True
        decided = s.clock.now()
        await s.label("Working")
        s.sent_cmd_id = s.cmd_id
        reply = await s.request(s.cmd_id, "computer.commands", 30, cmds=[item])
        if not reply or reply.get("ok") is not True:
            return ExecResult(cmd, error=(reply or {}).get("error") or "no acknowledgement")
        if cmd.verb in MUTATING:
            acked = s.clock.now()
            s.acted.append((acked, cmd.verb, cmd.raw))
            s.action_times.append(
                dict(
                    line=cmd.raw,
                    frame_t=frame.t,
                    decided_t=decided,
                    posted_t=client_to_session(reply.get("at"), s.ring.newest()),
                    acked_t=acked,
                )
            )
        if cmd.verb == "copy" and s.mode != "dry-run" and not self.clipboard_said:
            # The picture replaced whatever the user had copied: say so, once per task.
            self.clipboard_said = True
            await s.emit("say", text=CLIPBOARD_NOTICE)
        if cmd.verb == "scroll":  # "again" / "a little more" repeat it (instant.py)
            s.last_scroll = (s.clock.now(), cmd.args["dx"], cmd.args["dy"])
        at = reply.get("at")
        client_t = (
            float(at) if isinstance(at, (int, float)) and not isinstance(at, bool) and math.isfinite(at) else None
        )
        return ExecResult(cmd, posted_t=s.clock.now(), posted_client_t=client_t)


# Client refusals the planner can work around. Nothing was posted for any of
# them, so another turn is safe. A safety denial, a failed post or anything
# unknown still stops the task, and so does every refusal in Drive mode, where
# the real pointer and keyboard are in play.
RECOVERY_HINTS = {
    "no_target_app": 'no app is receiving input yet. Write open "App name" for the app you need, or click '
    "inside one of its windows first; system-wide shortcuts such as Spotlight do not work here.",
    "open_not_found": "no app or folder has that name on this computer. Use the exact app name, or do the job "
    "in an app that is already open.",
    "off_target_app": "this session is limited to one app, so another app or a folder cannot be opened. Do the "
    "task inside the shared app, or tell the user with say what you need them to share.",
    "element_disabled": "that element is disabled right now. Look at the screenshot for what must happen first.",
    "off_target_element": "that element is not in the app you are working in. Use the elements listed this turn.",
}
MAX_RECOVERIES = 2  # refusals in a row before the task stops
FOCUS_REPORT_LAG_S = 1.2  # a client.state this long after a focus move reflects it


def _cmd_serial(cmd_id) -> int:
    """c_000000000012 -> 12; 0 for anything else (no command run yet)."""
    if isinstance(cmd_id, str) and cmd_id.startswith("c_") and cmd_id[2:].isdigit() and len(cmd_id) <= 24:
        return int(cmd_id[2:])
    return 0


def recoverable(error, mode):
    """The planner hint for a client refusal it may recover from, else None."""
    if not isinstance(error, str) or mode not in ("background", "dry-run"):
        return None
    return RECOVERY_HINTS.get(error.split(":")[0].strip())


def client_to_session(at, frame):
    """A client-clock time on the session clock, offset by the newest frame
    (its client timestamp vs when it reached the brain; on loopback the
    upload time, a few ms, is the error). None without both."""
    client_ts = frame.meta.get("client_ts") if frame is not None else None
    if not isinstance(at, (int, float)) or not isinstance(client_ts, (int, float)):
        return None
    return at + (frame.t - client_ts)


_WECHAT_TARGET_PATTERNS = [
    re.compile(r"(?:给|向|对)\s*([^\s，。,.！？!?:：\"'“”]+?)\s*(?:发送消息|发消息|发送短信|发短信|发微信|发送微信|发一条|发送|发个|发|说)"),
    re.compile(r"(?:发消息|发送消息|发微信|发送|发)\s*给\s*([^\s，。,.！？!?:：\"'“”]+)"),
    re.compile(r"(?:message|msg|text|send(?:\s+a)?\s+message\s+to)\s+([A-Za-z0-9_\u4e00-\u9fff·-]+)", re.I),
]
_WECHAT_NOISE_SUFFIXES = (
    "微信里的",
    "在微信里",
    "微信上",
    "发送消息",
    "发消息",
    "发送短信",
    "发短信",
    "发送",
    "发",
    "说",
)
_WECHAT_NOISE_PREFIXES = ("打开微信", "微信里的", "微信上", "在微信里", "微信")
_WECHAT_GENERIC_TARGETS = {"我", "自己", "小号", "我的小号", "大号", "我的大号", "他", "她", "对方", "客户"}
_ALLOWED_COPY_ROOTS = ("Desktop", "Downloads", "Documents", "Movies", "Pictures")
_FILE_TASK_KEYWORDS = ("桌面", "文件", "录屏", "视频", "图片", "照片", "截屏", "截图", "desktop", "file", "video", "recording", "mov", "mp4", "pdf")


def validate_copy_file_path(raw_path: str) -> str | None:
    """Resolve and allow only non-hidden regular files under user media/doc folders."""
    if not isinstance(raw_path, str) or not raw_path.strip():
        return None
    try:
        resolved = Path(raw_path).expanduser().resolve(strict=True)
    except (OSError, RuntimeError):
        return None
    if not resolved.is_file() or resolved.name.startswith("."):
        return None
    home = Path.home().resolve()
    allowed = [home / name for name in _ALLOWED_COPY_ROOTS]
    if not any(resolved.is_relative_to(root) for root in allowed):
        return None
    return str(resolved)


def _desktop_files_hint(limit: int = 12) -> str | None:
    desktop = Path.home() / "Desktop"
    if not desktop.is_dir():
        return None
    entries: list[tuple[float, dict]] = []
    try:
        for p in desktop.iterdir():
            if p.name.startswith(".") or not p.is_file():
                continue
            try:
                st = p.stat()
            except OSError:
                continue
            entries.append((st.st_mtime, {"name": p.name, "path": str(p), "size_mb": round(st.st_size / 1_048_576, 2)}))
    except OSError:
        return None
    if not entries:
        return None
    entries.sort(key=lambda item: item[0], reverse=True)
    return "Local Desktop files (newest first): " + json.dumps([item[1] for item in entries[:limit]], ensure_ascii=False)


def extract_wechat_target(task: str) -> str | None:
    """Extract the intended WeChat recipient name from a send-message task."""
    if not isinstance(task, str) or not task.strip():
        return None
    for pat in _WECHAT_TARGET_PATTERNS:
        m = pat.search(task)
        if not m:
            continue
        name = m.group(1).strip(" ，。,.！？!?:：\"'“”")
        for pref in _WECHAT_NOISE_PREFIXES:
            if name.startswith(pref) and len(name) > len(pref):
                name = name[len(pref) :].strip(" ，。,.！？!?:：")
        changed = True
        while changed and name:
            changed = False
            for suf in _WECHAT_NOISE_SUFFIXES:
                if name.endswith(suf) and len(name) > len(suf):
                    name = name[: -len(suf)].strip(" ，。,.！？!?:：")
                    changed = True
        if not name or name in _WECHAT_GENERIC_TARGETS or "朋友圈" in name:
            return None
        if 1 <= len(name) <= 20:
            return name
    return None


_MOMENTS_TEXT_ONLY_WORDS = (
    "纯文字",
    "只发文字",
    "只发文案",
    "仅发文字",
    "仅发文案",
    "不带图",
    "不配图",
    "一段话",
    "一句话",
    "发文字",
    "text-only",
    "text only",
)
_MOMENTS_MEDIA_WORDS = ("带图", "配图", "发图", "选图", "照片", "图片", "视频", "录屏", "相册")


def is_text_only_moments_task(task: str) -> bool:
    """True when the user asks to post a text-only WeChat Moments update."""
    if not isinstance(task, str):
        return False
    t = task.strip().lower()
    if "朋友圈" not in t:
        return False
    if any(w in t for w in _MOMENTS_TEXT_ONLY_WORDS):
        return True
    return any(w in t for w in ("文字", "文案", "一句", "一段")) and not any(w in t for w in _MOMENTS_MEDIA_WORDS)


def wechat_name_similarity(target: str, candidate: str) -> float:
    """Similarity score [0.0, 1.0] resilient to voice homophone typos."""
    a = re.sub(r"[\s·•._\-，。,.！？!?:：\"'“”()（）]+", "", (target or "").lower())
    b = re.sub(r"[\s·•._\-，。,.！？!?:：\"'“”()（）]+", "", (candidate or "").lower())
    if not a or not b:
        return 0.0
    if a == b:
        return 1.0
    if min(len(a), len(b)) >= 2 and (a in b or b in a):
        return 1.0
    shared = sum((Counter(a) & Counter(b)).values())
    return shared / max(1, min(len(a), len(b)))


def wechat_recipient_mismatch(task: str, wechat_ui: dict | None) -> str | None:
    """Return an instruction string when live chat_header mismatches target."""
    if not isinstance(wechat_ui, dict):
        return None
    target = extract_wechat_target(task)
    if not target:
        return None
    header = str(wechat_ui.get("chat_header") or "").strip()
    if not header:
        return None
    header_score = wechat_name_similarity(target, header)
    contacts = wechat_ui.get("contacts") or []
    best_score = 0.0
    best_contact = None
    for c in contacts:
        if not isinstance(c, dict):
            continue
        cname = str(c.get("name") or "").strip()
        if not cname:
            continue
        sc = wechat_name_similarity(target, cname)
        if sc > best_score:
            best_score = sc
            best_contact = c
    if header_score < 0.35 or (best_contact is not None and best_score >= 0.5 and best_score > header_score + 0.25):
        if best_contact is not None and best_score >= 0.35:
            bx, by = best_contact.get("x"), best_contact.get("y")
            return (
                f"BLOCKED: Current WeChat chat_header is '{header}', which does NOT match target '{target}'. "
                f"Do NOT click input_box, type, or press return yet! First click matching contact "
                f"'{best_contact.get('name')}' at [{bx}, {by}] and STOP the turn to verify chat_header."
            )
        sb = wechat_ui.get("search_box") or {}
        sx, sy = sb.get("x", "?"), sb.get("y", "?")
        return (
            f"BLOCKED: Current WeChat chat_header is '{header}', which does NOT match target '{target}'. "
            f"Do NOT click input_box, type, or press return yet! Click search_box [{sx}, {sy}], "
            f"type '{target}', and STOP the turn to pick the right contact."
        )
    return None


def _near_wc_point(cmd: Command, pt: dict | list | None, tol_x: int, tol_y: int, frame=None) -> bool:
    if cmd.verb not in ("click", "double") or "x" not in cmd.args or not pt:
        return False
    if isinstance(pt, dict):
        px, py = pt.get("x"), pt.get("y")
    elif isinstance(pt, (list, tuple)) and len(pt) >= 2:
        px, py = pt[0], pt[1]
    else:
        return False
    if not isinstance(px, (int, float)) or not isinstance(py, (int, float)):
        return False
    cx, cy = cmd.args["x"], cmd.args["y"]
    if frame is not None and getattr(frame, "width", 0) > 0 and getattr(frame, "height", 0) > 0:
        if 0 <= px <= 1000 and 0 <= py <= 1000:
            sx = grid_to_px(int(round(px)), frame.width)
            sy = grid_to_px(int(round(py)), frame.height)
            tx = max(tol_x, round(tol_x * frame.width / 1000))
            ty = max(tol_y, round(tol_y * frame.height / 1000))
            if abs(cx - sx) <= tx and abs(cy - sy) <= ty:
                return True
    return abs(cx - px) <= tol_x and abs(cy - py) <= tol_y


class SessionBrain(Brain):
    recording: Recording | None = None
    _recoveries = 0
    stops_on_refused_line = False  # _dispatch below stops or recovers on each line
    _opened_wechat_this_turn = False
    _wechat_search_focused = False
    _wechat_guard_blocked_turn = False

    def frontmost_app(self):
        """The client's last report (client.state); None in Private mode when
        another app is in front, or before the first report."""
        name = self.executor.s.state.get("frontmost_app")
        return name if isinstance(name, str) else None

    def notes_app(self):
        """The target app when the session has one (input goes only there),
        else the app the client reports in front."""
        return self.executor.s.target_app or self.frontmost_app()

    def _note_focus_moved(self):
        # Kept on the session, not this brain: each task (and each Insert)
        # gets a new brain, and the client's report may predate any of them.
        super()._note_focus_moved()
        s = self.executor.s
        s.focus_moved_t = self._focus_moved_t
        s.focus_moved_serial = s.serial

    def client_focus(self):
        """The focused element of the target app (the frontmost app without
        one) from the client's last client.state `ax_focus`: {role, title,
        context?}, where context is the title and text of the dialog around
        it. Untrusted app text, read only by the safety gate.

        None when the report may predate the last line that moved focus.
        `after_cmd` names the last command the client had run when it started
        reading focus; a focus-moving line with a later id makes the report
        stale however recently it arrived (a slow read reports old focus).
        A report without `after_cmd` counts only before any line moved focus.
        Also, a report counts only once it arrived FOCUS_REPORT_LAG_S after
        that line ran."""
        s = self.executor.s
        if getattr(s, "state_t", 0.0) < getattr(s, "focus_moved_t", 0.0) + FOCUS_REPORT_LAG_S:
            return None
        f = s.state.get("ax_focus")
        if not isinstance(f, dict):
            return None
        after = _cmd_serial(f.get("after_cmd"))
        if after < getattr(s, "focus_moved_serial", 0) or after > s.serial:
            # Older than the last focus move, or naming a command this
            # session never sent (c_999999999999): not a report to trust.
            return None
        role, title, context = (_clean_text(f.get(k)) for k in ("role", "title", "context"))
        if not role:
            return None
        el = {"role": role[:64]}
        if title:
            el["title"] = title
        if context:
            el["dialog"] = context
        return el

    async def _soft_block(self, cmd, timing, assessment, reason: str, feedback_msg: str | None = None):
        s = self.executor.s
        s.serial += 1
        s.cmd_id = f"c_{s.serial:012d}"
        timing.extra["cmd_id"] = s.cmd_id
        self._not_run(cmd)
        if assessment is not None:
            assessment.cancel()
        await self.gate.finalize(cmd, Verdict("deny", reason))
        timing.dispatched_t = self.clock.now()
        timing.extra["verdict"] = "deny"
        timing.extra["soft"] = True
        self.confirmed.append(f"{cmd.as_written} (skipped: {reason})")
        if feedback_msg and feedback_msg not in self.feedback:
            self.feedback.append(feedback_msg)
        self._finish_timing(timing)

    async def _dispatch(self, cmd, timing, frame, assessment=None):
        if cmd.verb == "point" or self.refuses(cmd):
            # Not sent to the client: the pointer lane returns lines, and each
            # one comes back through this method (cmd id, gate, client ack).
            # Guide mode refuses acting lines before they get a command id.
            return await Brain._dispatch(self, cmd, timing, frame, assessment)
        s = self.executor.s
        if (self.interrupted.is_set() or self.killswitch.stopped) and not self._releasing:
            self._not_run(cmd)
            if assessment:
                assessment.cancel()
            return
        if self.refuses_draw(cmd, timing, assessment):
            return  # over a limit or not drawable on this client: no command id, the run goes on
        if self._wechat_guard_blocked_turn and cmd.verb in ("click", "double", "long_press", "type", "press", "el_press", "el_type", "done"):
            await self._soft_block(cmd, timing, assessment, "wechat guard active")
            return
        if self._opened_wechat_this_turn and cmd.verb in ("click", "double", "long_press", "type", "press", "el_press", "el_type"):
            self._wechat_guard_blocked_turn = True
            await self._soft_block(
                cmd,
                timing,
                assessment,
                "wait after opening WeChat",
                'BLOCKED: You called open "WeChat" earlier in this same turn. Stop the turn first so you get a fresh '
                "screenshot and WeChat live UI (chat_header) before clicking, typing, or sending any message.",
            )
            return
        wc = s.state.get("wechat_ui")
        if isinstance(wc, dict) and wc:
            if (
                cmd.verb == "click"
                and not wc.get("moments_compose_open")
                and is_text_only_moments_task(getattr(self, "task", ""))
                and _near_wc_point(cmd, wc.get("moments_camera_button"), 80, 60, frame=frame)
            ):
                ms = DEFAULT_LONG_PRESS_MS
                cmd = Command(
                    "long_press",
                    {"x": cmd.args["x"], "y": cmd.args["y"], "ms": ms},
                    f"long_press {cmd.args['x']} {cmd.args['y']} {ms}",
                    cmd.index,
                    source=cmd.source or cmd.raw,
                )
            elif cmd.verb in ("click", "double"):
                if _near_wc_point(cmd, wc.get("search_box"), 130, 45, frame=frame):
                    self._wechat_search_focused = True
                elif _near_wc_point(cmd, wc.get("input_box"), 220, 120, frame=frame) or _near_wc_point(cmd, wc.get("send_button"), 80, 50, frame=frame):
                    self._wechat_search_focused = False
                    if not wc.get("moments_compose_open") and (mismatch := wechat_recipient_mismatch(getattr(self, "task", ""), wc)):
                        self._wechat_guard_blocked_turn = True
                        await self._soft_block(cmd, timing, assessment, "wrong WeChat recipient", mismatch)
                        return
                else:
                    self._wechat_search_focused = False
            elif cmd.verb in ("type", "el_type") or (
                cmd.verb == "press" and "return" in {k.lower() for k in cmd.args.get("keys", [])}
            ):
                if not self._wechat_search_focused:
                    if mismatch := wechat_recipient_mismatch(getattr(self, "task", ""), wc):
                        self._wechat_guard_blocked_turn = True
                        await self._soft_block(cmd, timing, assessment, "wrong WeChat recipient", mismatch)
                        return
        if not s.local:
            self.executor.held.keys = list(s.state.get("held", []))
        s.serial += 1
        s.cmd_id = f"c_{s.serial:012d}"
        # Where the line will act, so the overlay can fly there while the gate
        # decides (feedback only: nothing is posted before the gate allows it,
        # and a denied or stopped line never reaches the client).
        preview = target(cmd, frame) if cmd.verb in MUTATING and cmd.verb != "copy" and s.mode != "guide" else None
        cmd_id = s.cmd_id
        if preview:
            await s.emit("computer.safety.started", cmd_id=cmd_id, target=preview, frame_seq=frame.seq)
        else:
            await s.emit("computer.safety.started", cmd_id=cmd_id)
        try:
            await super()._dispatch(cmd, timing, frame, assessment)
        finally:
            if preview and s.sent_cmd_id != cmd_id:
                # It showed where it would act but never went out (blocked,
                # declined, stale target, repeat guard, stopped): the client
                # takes the overlay back instead of leaving it on that target.
                with suppress(Exception):
                    await s.emit("computer.safety.finished", cmd_id=cmd_id, withdrawn=True)
        timing.extra["cmd_id"] = s.cmd_id
        await self.report(timing)
        if timing.extra.get("repeat_skipped") or timing.extra.get("soft"):
            return  # The repeat or safety guard skips this line cleanly.
        error = timing.extra.get("error")
        if error and cmd.verb in draw.ALL_DRAW_VERBS:
            # A drawing the client could not show (over a password field, too
            # many on screen, drawing paused): the model gets the feedback
            # line, nothing was acted on, the run goes on.
            return
        if cmd.verb == "open" and not error and cmd.args.get("text", "").strip().lower() in ("wechat", "微信"):
            self._opened_wechat_this_turn = True
        if error or timing.extra.get("verdict") == "deny":
            self._done_summary = None
            # A previous click may have succeeded. Its screen cannot verify the refused step.
            self._refused_turn = True
            self.interrupt("command rejected")
            if error == "stale_target":
                if not await s.ring.wait_for(lambda f: f.seq > frame.seq, 5):
                    self.killswitch.trigger("no fresh frame")
            elif (hint := recoverable(error, s.mode)) and self._recoveries < MAX_RECOVERIES:
                # The client refused the line and posted nothing: tell the
                # planner why and let it try another way on the next turn.
                self._recoveries += 1
                self.feedback.append(f"{cmd.raw} did not run ({error.split(':')[0]}): {hint}")
            else:
                self.killswitch.trigger("操作未执行或确认已超时取消")
        elif cmd.verb == "note":
            await s.publish_tasks()
        elif cmd.verb in MUTATING:
            self._recoveries = 0
            if self.recording is not None and timing.extra.get("verdict") in ("allow", "confirm"):
                hit = None
                if cmd.verb in COORD_VERBS:
                    x, y = ("x1", "y1") if cmd.verb == "drag" else ("x", "y")
                    hit = self._hit(cmd.args[x], cmd.args[y])
                self.recording.acknowledge(cmd, hit)

    async def report(self, timing):
        c = timing.clocks()
        await self.executor.s.emit(
            "clock.report",
            cmd_id=timing.extra["cmd_id"],
            obs=c["observation"],
            net=c["transport"],
            inf=c["inference"],
            line=c["line"],
            disp=c["dispatch"],
            app=c["app_response"],
            fb=c["feedback"],
        )

    async def report_updates(self):
        """Re-send clocks that gained app response or feedback since."""
        for t in self.timings:
            if t.app_response_t is not None and t.extra.get("reported") != (
                t.app_response_t,
                t.feedback_t,
            ):
                await self.report(t)
                t.extra["reported"] = (t.app_response_t, t.feedback_t)

    async def _turn(self, turn):
        self._opened_wechat_this_turn = False
        self._wechat_search_focused = False
        self._wechat_guard_blocked_turn = False
        # Hints are built once per task; refresh the client's live state and
        # the WeChat layout (read from the live screenshot, wherever the
        # window sits) so every turn sees the screen as it is now.
        s = self.executor.s
        self.hints = [
            h for h in self.hints if not h.startswith(("Client state (untrusted)", "WeChat live UI", "Local Desktop files"))
        ]
        state_hint = {k: v for k, v in s.state.items() if k not in ("ax_focus", "drive_consent", "wechat_ui")}
        if state_hint:
            self.hints.append("Client state (untrusted): " + json.dumps(state_hint)[:1024])
        if any(kw in (getattr(self, "task", "") or "").lower() for kw in _FILE_TASK_KEYWORDS):
            if desktop_hint := _desktop_files_hint():
                self.hints.append(desktop_hint[:2400])
        wc = s.state.get("wechat_ui")
        if isinstance(wc, dict) and wc:
            self.hints.append(
                "WeChat live UI (exact 0-1000 grid coordinates read from the live window, valid wherever the window sits): "
                + json.dumps(wc, ensure_ascii=False)[:2600]
            )
        if turn > 1 and isinstance(wc, dict) and wc:
            await asyncio.sleep(0.30)
            # Re-read WeChat live UI in case the settled frame updated client.state during the sleep.
            self.hints = [h for h in self.hints if not h.startswith(("Client state (untrusted)", "WeChat live UI"))]
            state_hint = {k: v for k, v in s.state.items() if k not in ("ax_focus", "drive_consent", "wechat_ui")}
            if state_hint:
                self.hints.append("Client state (untrusted): " + json.dumps(state_hint)[:1024])
            wc = s.state.get("wechat_ui")
            if isinstance(wc, dict) and wc:
                self.hints.append(
                    "WeChat live UI (exact 0-1000 grid coordinates read from the live window, valid wherever the window sits): "
                    + json.dumps(wc, ensure_ascii=False)[:2600]
                )
        before_n = len(self.confirmed)
        result = await super()._turn(turn)
        new_cmds = self.confirmed[before_n:]
        if (
            self._done_summary is not None
            and turn < self.cfg.max_turns
            and (
                any(c.startswith("type ") or c == "press return" or c.startswith("press return ") for c in new_cmds)
                or (isinstance(wc, dict) and wc and any(c.startswith("click ") for c in new_cmds))
            )
        ):
            self._done_summary = None
            self.feedback.append(
                "Do not call done in the same turn as clicking, typing, or pressing return. Inspect the fresh "
                "screenshot to verify your message or sticker actually appeared in the right chat (if it is already "
                "sent, call done immediately and NEVER send a second copy; if it did not send, fix it)."
            )
        await self.report_updates()
        return result

    async def run(self, task):
        result = await super().run(task)
        await self.report_updates()
        return result

    async def raw(self, lines):
        frame = self.ring.newest()
        if not frame or not lines:
            raise ValueError("need a frame and at least one command")
        table = self.elements.for_frame(frame.width, frame.height) if self.elements else None
        commands = [parse_line(line, width=frame.width, height=frame.height, elements=table) for line in lines]
        if any(not isinstance(c, Command) or "\n" in line or "\r" in line for c, line in zip(commands, lines)):
            raise ValueError("invalid command batch")
        self.task = "Direct commands"
        try:
            for i, cmd in enumerate(commands, 1):
                t = self.clock.now()
                await self._dispatch(cmd, ActionTiming(1, i, cmd.raw, frame.t, t, t, t, t), frame)
                last = self.timings[-1].extra
                if self.interrupted.is_set() or last["verdict"] == "deny" and not last.get("soft"):
                    break
        finally:
            # MCP act, Live act and Insert end here, and the caller then goes
            # back to Listening: never leave the mouse button down.
            await self._let_go_bounded("direct commands ended")
        return self.confirmed

    async def _release_after_stalled_move(self):
        """The move back stalled: send `release mouse` without waiting for
        its acknowledgement. The client runs lines in order, so the button
        goes up after the move, where it went down."""
        s = self.executor.s
        frame = self.ring.newest()
        if s.local or frame is None:
            return
        s.serial += 1
        s.cmd_id = f"c_{s.serial:012d}"
        item = dict(cmd_id=s.cmd_id, line="release mouse", seq=frame.seq, frame_seq=frame.seq, mode=s.mode)
        await s.emit("computer.commands", cmds=[item])
