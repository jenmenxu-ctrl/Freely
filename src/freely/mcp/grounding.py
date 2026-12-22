"""Streaming early-stop visual grounding and binary screen verification engine."""

from __future__ import annotations

import asyncio
import base64
import json
import os
import re
import time
import urllib.request
from dataclasses import dataclass
from typing import Sequence

import httpx

DEFAULT_CLOUDBASE_URL = "http://127.0.0.1:3425/v1"
DEFAULT_CLOUDBASE_MODEL = "cloudbase/deepseek-v4.1-flash-1017"
DEFAULT_LOCAL_URL = "http://127.0.0.1:18888/v1"

_NUM = r"(-?\d+(?:\.\d+)?)"
_LABELLED_RE = re.compile(rf'"(?:point_2d|point)"\s*:\s*\[\s*{_NUM}\s*,\s*{_NUM}\s*\]')
_XY_RE = re.compile(rf'"x"\s*:\s*{_NUM}\s*,\s*"y"\s*:\s*{_NUM}')
_BARE_RE = re.compile(rf"[\[(]\s*{_NUM}\s*,\s*{_NUM}\s*[\])]")
_LABELLED_ALL_RE = re.compile(_LABELLED_RE.pattern)

LOCATE_SYSTEM = "Reply with the JSON object only, no explanation."


def detect_mime(image_bytes: bytes) -> str:
    """Detect PNG vs JPEG image bytes without decoding pixels."""
    if image_bytes.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    return "image/jpeg"


def parse_pair(text: str, *, final: bool = True) -> tuple[float, float] | None:
    """Extract first labelled coordinate pair; allow bare pairs only when final=True."""
    m = _LABELLED_RE.search(text) or _XY_RE.search(text)
    if m:
        return float(m.group(1)), float(m.group(2))
    if final:
        matches = list(_BARE_RE.finditer(text))
        if matches:
            last = matches[-1]
            return float(last.group(1)), float(last.group(2))
    return None


def parse_pairs(text: str) -> list[tuple[float, float]]:
    """Extract all complete labelled coordinate pairs in order (safe on partial SSE streams)."""
    return [(float(m.group(1)), float(m.group(2))) for m in _LABELLED_ALL_RE.finditer(text)]


def to_pixels(
    pair: tuple[float, float] | None,
    convention: str,
    width: int,
    height: int,
) -> tuple[int, int] | None:
    """Convert normalized/pixel coordinates to valid image pixel coordinates."""
    if pair is None or width <= 0 or height <= 0:
        return None
    a, b = pair
    if convention == "norm1000yx":
        a, b = b, a
    if convention in ("norm1000", "norm1000yx"):
        px = round(a * width / 1000.0)
        py = round(b * height / 1000.0)
    elif convention == "norm1":
        px = round(a * width)
        py = round(b * height)
    elif convention == "pixels":
        px = round(a)
        py = round(b)
    else:
        raise ValueError(f"Unknown coordinate convention: {convention!r}")
    if 0 <= px < width and 0 <= py < height:
        return px, py
    return None


def parse_yes(text: str) -> bool:
    """Parse concise yes/no vision verification responses."""
    return bool(re.match(r"^\s*[\"'`]?\s*(?:(?:yes|true)\b|是)", text, re.IGNORECASE))


@dataclass(slots=True)
class GrounderTarget:
    base_url: str
    model: str
    api_key: str = ""
    convention: str = "norm1000"


def _probe_models(base_url: str, timeout_s: float = 0.6) -> list[str]:
    url = base_url.rstrip("/") + "/models"
    try:
        with urllib.request.urlopen(url, timeout=timeout_s) as resp:
            if resp.status != 200:
                return []
            payload = json.loads(resp.read().decode("utf-8"))
            return [
                str(item["id"])
                for item in (payload.get("data") or [])
                if isinstance(item, dict) and item.get("id")
            ]
    except Exception:
        return []


def resolve_grounder() -> GrounderTarget:
    """Resolve the active fast grounder endpoint: env override -> Magpie 3425 -> local oMLX 18888."""
    env_url = os.getenv("FREELY_GROUNDER_URL", "").strip()
    env_model = os.getenv("FREELY_GROUNDER_MODEL", "").strip()
    env_key = os.getenv("FREELY_GROUNDER_KEY", "").strip()
    env_conv = os.getenv("FREELY_GROUNDER_CONVENTION", "norm1000").strip() or "norm1000"
    if env_url and env_model:
        return GrounderTarget(env_url.rstrip("/"), env_model, env_key, env_conv)

    cb_models = _probe_models(DEFAULT_CLOUDBASE_URL)
    if cb_models:
        model = env_model or (
            DEFAULT_CLOUDBASE_MODEL if DEFAULT_CLOUDBASE_MODEL in cb_models else cb_models[0]
        )
        return GrounderTarget(DEFAULT_CLOUDBASE_URL, model, env_key, env_conv)

    local_models = _probe_models(DEFAULT_LOCAL_URL)
    if local_models:
        return GrounderTarget(DEFAULT_LOCAL_URL, env_model or local_models[0], env_key, env_conv)

    return GrounderTarget(
        DEFAULT_CLOUDBASE_URL,
        env_model or DEFAULT_CLOUDBASE_MODEL,
        env_key,
        env_conv,
    )


def _locate_prompt(description: str, convention: str, width: int, height: int) -> str:
    if convention == "norm1000":
        return f'Locate {description} in the image. Output JSON {{"point_2d": [x, y]}}.'
    if convention == "norm1000yx":
        return f'Locate {description} in the image. Output JSON {{"point": [y, x]}} with y and x normalized to 0-1000.'
    if convention == "norm1":
        return f'Locate {description} in the image. Output JSON {{"point": [x, y]}} with x and y as fractions 0..1.'
    return f'The image is {width}x{height} px, top-left origin. Locate {description}. Output JSON {{"point": [x, y]}}.'


def _locate_many_prompt(descriptions: Sequence[str], convention: str, width: int, height: int) -> str:
    items = "\n".join(f"{i + 1}. {desc}" for i, desc in enumerate(descriptions))
    if convention == "norm1000":
        return (
            f"Locate each of these {len(descriptions)} elements in the image:\n{items}\n"
            'Output a JSON array with one object per element in the same order: [{"point_2d": [x, y]}, ...].'
        )
    if convention == "norm1000yx":
        return (
            f"Locate each of these {len(descriptions)} elements in the image:\n{items}\n"
            'Output a JSON array with one object per element in the same order: [{"point": [y, x]}, ...].'
        )
    return (
        f"Locate each of these {len(descriptions)} elements in the {width}x{height} image:\n{items}\n"
        'Output a JSON array with one object per element in the same order: [{"point": [x, y]}, ...].'
    )


class StreamGrounder:
    """Async OpenAI-compatible vision client with SSE early-stop on coordinate completion."""

    def __init__(self, target: GrounderTarget | None = None):
        self._explicit_target = target

    def target(self) -> GrounderTarget:
        return self._explicit_target or resolve_grounder()

    async def _ask_stream(
        self,
        image_bytes: bytes,
        prompt: str,
        *,
        system: str | None = None,
        max_tokens: int = 96,
        timeout_s: float = 15.0,
        stop_check=None,
    ) -> dict:
        tgt = self.target()
        mime = detect_mime(image_bytes)
        b64 = base64.b64encode(image_bytes).decode("ascii")
        messages: list[dict] = []
        if system:
            messages.append({"role": "system", "content": system})
        messages.append(
            {
                "role": "user",
                "content": [
                    {"type": "image_url", "image_url": {"url": f"data:{mime};base64,{b64}"}},
                    {"type": "text", "text": prompt},
                ],
            }
        )
        payload = {
            "model": tgt.model,
            "messages": messages,
            "max_tokens": max_tokens,
            "temperature": 0.0,
            "stream": True,
        }
        if "deepseek" in tgt.model.lower() or "hy" in tgt.model.lower():
            payload["thinking"] = {"type": "disabled"}

        headers = {"Content-Type": "application/json"}
        if tgt.api_key:
            headers["Authorization"] = f"Bearer {tgt.api_key}"

        t0 = time.perf_counter()
        text = ""
        first_token_ms: float | None = None
        early_stopped = False

        async with httpx.AsyncClient(timeout=timeout_s) as client:
            async with client.stream(
                "POST",
                f"{tgt.base_url}/chat/completions",
                headers=headers,
                json=payload,
            ) as resp:
                if resp.status_code >= 400:
                    body = (await resp.aread()).decode("utf-8", errors="replace")[:300]
                    raise RuntimeError(f"grounder HTTP {resp.status_code}: {body}")

                async for line in resp.aiter_lines():
                    line = line.strip()
                    if not line.startswith("data:"):
                        continue
                    data = line[5:].strip()
                    if data == "[DONE]":
                        break
                    try:
                        msg = json.loads(data)
                    except json.JSONDecodeError:
                        continue
                    choices = msg.get("choices") or []
                    if not choices:
                        continue
                    delta = (choices[0].get("delta") or {}).get("content")
                    if not delta:
                        continue
                    if first_token_ms is None:
                        first_token_ms = (time.perf_counter() - t0) * 1000.0
                    text += delta
                    if stop_check is not None and stop_check(text):
                        early_stopped = True
                        break

        return {
            "text": text,
            "ms": round((time.perf_counter() - t0) * 1000.0, 1),
            "first_token_ms": round(first_token_ms, 1) if first_token_ms is not None else None,
            "early_stopped": early_stopped,
            "model": tgt.model,
            "convention": tgt.convention,
        }

    async def locate(
        self,
        image_bytes: bytes,
        width: int,
        height: int,
        description: str,
        *,
        timeout_s: float = 15.0,
    ) -> dict:
        tgt = self.target()
        prompt = _locate_prompt(description, tgt.convention, width, height)

        def _done(partial: str) -> bool:
            return parse_pair(partial, final=False) is not None

        res = await self._ask_stream(
            image_bytes,
            prompt,
            system=LOCATE_SYSTEM,
            max_tokens=80,
            timeout_s=timeout_s,
            stop_check=_done,
        )
        pair = parse_pair(res["text"], final=True)
        pt = to_pixels(pair, res["convention"], width, height)
        return {
            "point": list(pt) if pt is not None else None,
            "size": [width, height],
            "raw": res["text"].strip(),
            "ms": res["ms"],
            "first_token_ms": res["first_token_ms"],
            "early_stopped": res["early_stopped"],
            "model": res["model"],
        }

    async def locate_many(
        self,
        image_bytes: bytes,
        width: int,
        height: int,
        descriptions: Sequence[str],
        *,
        timeout_s: float = 20.0,
    ) -> list[dict]:
        if not descriptions:
            return []
        if len(descriptions) == 1:
            return [await self.locate(image_bytes, width, height, descriptions[0], timeout_s=timeout_s)]

        tgt = self.target()
        prompt = _locate_many_prompt(descriptions, tgt.convention, width, height)
        expected = len(descriptions)

        def _done_all(partial: str) -> bool:
            return len(parse_pairs(partial)) >= expected

        res = await self._ask_stream(
            image_bytes,
            prompt,
            system=LOCATE_SYSTEM,
            max_tokens=max(128, expected * 48),
            timeout_s=timeout_s,
            stop_check=_done_all,
        )
        pairs = parse_pairs(res["text"])
        out: list[dict] = []
        for idx, desc in enumerate(descriptions):
            pair = pairs[idx] if idx < len(pairs) else None
            pt = to_pixels(pair, res["convention"], width, height)
            if pt is None:
                # Fall back to targeted single-item locate when an array entry failed to parse.
                out.append(await self.locate(image_bytes, width, height, desc, timeout_s=timeout_s))
            else:
                out.append(
                    {
                        "point": list(pt),
                        "size": [width, height],
                        "raw": res["text"].strip(),
                        "ms": res["ms"],
                        "first_token_ms": res["first_token_ms"],
                        "early_stopped": res["early_stopped"],
                        "model": res["model"],
                    }
                )
        return out

    async def vision_check(
        self,
        image_bytes: bytes,
        question: str,
        *,
        timeout_s: float = 12.0,
    ) -> dict:
        prompt = f"Answer yes or no only. Question: {question}"

        def _done(partial: str) -> bool:
            stripped = partial.strip()
            return bool(re.match(r"^(?:yes|no|true|false|是|否)\b", stripped, re.IGNORECASE))

        res = await self._ask_stream(
            image_bytes,
            prompt,
            system="Reply with yes or no only.",
            max_tokens=12,
            timeout_s=timeout_s,
            stop_check=_done,
        )
        return {
            "yes": parse_yes(res["text"]),
            "raw": res["text"].strip(),
            "ms": res["ms"],
            "early_stopped": res["early_stopped"],
            "model": res["model"],
        }
