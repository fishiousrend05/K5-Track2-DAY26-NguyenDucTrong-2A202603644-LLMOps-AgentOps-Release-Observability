"""Test của riêng học viên: B1 canary sticky + vài trường hợp biên của gate/digest/release/drift."""

import json

import pytest

from lab.bundle import compute_digest
from lab.canary import StickyRouter
from lab.drift import psi
from lab.gate import QUALITY_CHECKS, decide


# ---------- B1: canary sticky ----------
def test_open_session_keeps_bundle_when_percent_increases():
    """Tăng 5% -> 25% -> 50% không được đổi cohort của session đang mở.
    Nếu assign bốc thăm lại theo tỉ lệ hiện tại, các session stable ở bucket 5..49 sẽ chuyển sang canary -> fail."""
    r = StickyRouter()
    r.set_percent(5)
    sessions = [f"T-{i}" for i in range(300)]
    first = {s: r.assign(s) for s in sessions}
    assert "stable" in first.values()
    for pct in (25, 50):
        r.set_percent(pct)
        assert {s: r.assign(s) for s in sessions} == first


def test_new_sessions_follow_new_percent():
    r = StickyRouter()
    r.set_percent(50)
    new = [f"N-{i}" for i in range(400)]
    canary = sum(r.assign(s) == "canary" for s in new)
    assert 0.35 < canary / len(new) < 0.65
    assert all(r.assign(s) == ("canary" if r.bucket(s) < 50 else "stable") for s in new)


def test_abort_drains_canary_and_routes_new_sessions_to_stable():
    r = StickyRouter()
    r.set_percent(100)
    open_canary = [r.assign(s) and s for s in ("b", "a", "c")]
    drained = r.abort()
    assert drained == sorted(open_canary)
    assert r.canary_percent == 0 and r.aborted
    assert r.assign("brand-new") == "stable"
    assert r.assign("a") == "canary"  # session cũ giữ cohort cho tới khi drain xong
    r.end_session("a")
    assert r.assign("a") == "stable"


def test_abort_sets_percent_zero_even_if_set_again_before():
    r = StickyRouter()
    r.set_percent(30)
    r.abort()
    r.set_percent(100)  # sau abort, session mới vẫn stable
    assert r.assign("x-after-abort") == "stable"


# ---------- Gate: các trường hợp biên ----------
def test_gate_small_drop_above_absolute_still_fails(policy, metrics):
    g = decide(metrics(score=0.90), metrics(score=0.85), policy)
    assert g["decision"] == "FAIL"
    assert [c["name"] for c in g["checks"]] == list(QUALITY_CHECKS)
    assert any(c["name"] == "score_drop" and not c["ok"] for c in g["checks"])


def test_gate_drop_exactly_at_threshold_passes(policy, metrics):
    assert decide(metrics(score=0.82), metrics(score=0.80), policy)["decision"] == "PASS"


def test_gate_reports_all_failed_checks(policy, metrics):
    g = decide(metrics(), metrics(json_valid_rate=0.5, tool_error_rate=0.5, score=0.1,
                                  p95_latency_ms=9999, cost_per_item_usd=1.0), policy)
    assert g["decision"] == "FAIL" and len(g["reasons"]) == 5
    assert not any(c["ok"] for c in g["checks"])


@pytest.mark.parametrize("who,kw", [
    ("candidate", {"judge_coverage": 0.5}),
    ("baseline", {"n": 3}),
    ("candidate", {"score": None}),
    ("baseline", {"p95_latency_ms": 0}),
    ("baseline", {"cost_per_item_usd": 0}),
])
def test_gate_inconclusive_beats_fail(policy, metrics, who, kw):
    bad = metrics(tool_error_rate=0.9, **kw)
    base, cand = (bad, metrics(tool_error_rate=0.9)) if who == "baseline" else (metrics(), bad)
    g = decide(base, cand, policy)
    assert g["decision"] == "INCONCLUSIVE" and g["reasons"]


def test_gate_missing_key_is_inconclusive(policy, metrics):
    m = metrics()
    del m["tool_error_rate"]
    assert decide(metrics(), m, policy)["decision"] == "INCONCLUSIVE"


# ---------- Digest ----------
def test_digest_independent_of_key_order():
    a = {"model": "m", "params": {"temperature": 0.2, "max_tokens": 256}, "prompt": "p", "tools": []}
    b = {"tools": [], "prompt": "p", "params": {"max_tokens": 256, "temperature": 0.2}, "model": "m"}
    assert compute_digest(a) == compute_digest(b)
    assert compute_digest({**a, "commit_message": "x", "name": "y"}) == compute_digest(a)
    c = json.loads(json.dumps(a))
    c["tools"] = [{"name": "lookup_order", "parameters": {"orderId": "string"}}]
    assert compute_digest(c) != compute_digest(a)


# ---------- Drift ----------
def test_psi_zero_and_positive():
    e = {"a": 0.5, "b": 0.5}
    assert psi(e, e) == pytest.approx(0.0)
    assert psi(e, {"a": 0.9, "b": 0.1}) > 0.2
    assert psi({"a": 1.0}, {"b": 1.0}) > 0  # key thiếu được coi là 0 + eps


# ---------- Release ----------
from test_public import FakeBundle, FakeRegistry, _run  # noqa: E402


def test_release_inconclusive_pauses(tmp_path, policy):
    reg, rec = _run(tmp_path, policy, "INCONCLUSIVE")
    assert rec["action"] == "paused" and reg.labels["production"] == 1
    assert rec["production_version_after"] == 1 and rec["override"] is None


def test_release_valid_override_promotes(tmp_path, policy):
    ov = {"name": "emergency-promotion-v1", "reason": "sales", "ticket": "INC-1"}
    reg, rec = _run(tmp_path, policy, "FAIL", override=ov)
    assert rec["action"] == "override-promoted" and reg.labels["production"] == 2
    assert rec["override"] == ov and rec["production_version_after"] == 2


def test_release_unknown_override_raises_and_writes_nothing(tmp_path, policy):
    with pytest.raises(ValueError):
        _run(tmp_path, policy, "FAIL", override={"name": "yolo", "reason": "x", "ticket": "INC-1"})
    assert not (tmp_path / "audit.jsonl").exists()


def test_release_record_has_all_fields(tmp_path, policy):
    from lab.release import AUDIT_FIELDS
    _, rec = _run(tmp_path, policy, "PASS")
    assert set(AUDIT_FIELDS) <= set(rec)
    assert rec["release_id"] == "rel-test" and rec["stage"] == "production"
