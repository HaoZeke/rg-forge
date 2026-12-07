from __future__ import annotations

import re
import tomllib
from pathlib import Path

import yaml

ROOT = Path(__file__).parents[1]
WORKFLOW_YML = ROOT / ".github" / "workflows" / "build.yml"
WORKFLOW_NCL = ROOT / "ci" / "gha" / "workflow.ncl"
PIXI_TOML = ROOT / "pixi.toml"
PIXI_LOCK = ROOT / "pixi.lock"

SHA_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+@[0-9a-f]{40}$")
HEX40_RE = re.compile(r"^[0-9a-f]{40}$")


def test_pr_build_has_no_oidc_write_permission() -> None:
    wf = yaml.safe_load(WORKFLOW_YML.read_text(encoding="utf-8"))
    build_perms = wf["jobs"]["build"].get("permissions", {})
    assert "id-token" not in build_perms, f"PR-reachable build job must not hold id-token: {build_perms}"
    assert build_perms.get("contents") == "read"

    publish = wf["jobs"]["publish"]
    assert publish["needs"] == ["build"]
    cond = publish.get("if", "")
    assert "github.event_name == 'push'" in cond
    assert "github.ref == 'refs/heads/main'" in cond
    assert publish.get("permissions", {}).get("id-token") == "write"


def test_all_workflow_actions_are_sha_pinned() -> None:
    wf = yaml.safe_load(WORKFLOW_YML.read_text(encoding="utf-8"))
    uses_refs: list[str] = []
    for job in wf["jobs"].values():
        for step in job.get("steps", []):
            if "uses" in step:
                uses_refs.append(step["uses"])
    assert uses_refs, "expected at least one action step"
    for ref in uses_refs:
        assert SHA_RE.match(ref), f"action ref is not pinned to a 40-char SHA: {ref}"

    ncl_text = WORKFLOW_NCL.read_text(encoding="utf-8")
    ncl_uses = re.findall(r'uses\s*=\s*"([^"]+)"', ncl_text)
    assert ncl_uses, "expected action refs in workflow.ncl"
    for ref in ncl_uses:
        assert SHA_RE.match(ref), f"workflow.ncl ref is not pinned to a 40-char SHA: {ref}"


def test_build_records_provenance_metadata() -> None:
    wf = yaml.safe_load(WORKFLOW_YML.read_text(encoding="utf-8"))
    step_names = [s.get("name", "") for s in wf["jobs"]["build"]["steps"]]
    assert "Record build provenance" in step_names


def test_pixi_git_dependencies_pin_immutable_revs() -> None:
    manifest = tomllib.loads(PIXI_TOML.read_text(encoding="utf-8"))
    lock_text = PIXI_LOCK.read_text(encoding="utf-8")
    pypi_deps = manifest.get("pypi-dependencies", {})
    git_deps = {k: v for k, v in pypi_deps.items() if isinstance(v, dict) and "git" in v}
    assert git_deps, "expected git dependency in pixi.toml"
    for name, spec in git_deps.items():
        rev = spec.get("rev", "")
        assert HEX40_RE.match(rev), f"git dependency {name} must pin a 40-char rev, got {spec!r}"
        assert f"#{rev}" in lock_text, f"pinned rev {rev} for {name} not present in pixi.lock"
