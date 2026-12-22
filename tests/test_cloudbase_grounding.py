"""Tests for CloudBase provider routing and streaming early-stop visual grounding."""

from freely.cli import _key_vendor
from freely.commands import NORM1000, model_space
from freely.config import Config
from freely.mcp.grounding import parse_pair, parse_pairs, parse_yes, to_pixels
from freely.providers import get_provider


def test_cloudbase_provider_no_key_and_norm1000():
    cfg = Config()
    assert _key_vendor("cloudbase:cloudbase/deepseek-v4.1-flash-1017") is None
    assert model_space("cloudbase/deepseek-v4.1-flash-1017") == NORM1000
    assert model_space("cloudbase/hy4-flash") == NORM1000

    p = get_provider("cloudbase:cloudbase/deepseek-v4.1-flash-1017", cfg)
    assert p.base_url == "http://127.0.0.1:3425/v1"
    assert p.coordinate_space == NORM1000
    assert p.ark_think_off is True
    payload = p.payload([], (), 100)
    assert payload.get("thinking") == {"type": "disabled"}


def test_streaming_grounding_parsers_and_scaling():
    # Early partial text with no closing bracket yet -> None when final=False
    assert parse_pair('{"point_2d": [500, ', final=False) is None
    # Once coordinate pair closes -> immediate hit even with trailing junk
    assert parse_pair('{"point_2d": [500, 250]} some explanation', final=False) == (500.0, 250.0)
    assert to_pixels((500.0, 250.0), "norm1000", 1280, 720) == (640, 180)
    assert to_pixels((250.0, 500.0), "norm1000yx", 1000, 800) == (500, 200)
    assert parse_pairs('[{"point_2d": [100, 200]}, {"point_2d": [300, 400') == [(100.0, 200.0)]
    assert parse_yes("Yes, it shows 413.") is True
    assert parse_yes("No, still loading") is False
