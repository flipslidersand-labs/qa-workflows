#!/usr/bin/env python3
"""
dep-policy-check — dependency drift detection.

Reads dep-policy.yaml in the repo root, loads the referenced profile from
dependency-policy/profiles/, then compares baseline versions with the
actual versions found in package.json / pyproject.toml.

Exit codes:
  0  no drift
  1  drift detected (missing / mismatch / expired override)
  2  abnormal (profile or policy dir not found, invalid YAML, invalid expires, exception)
"""
import argparse
import json
import re
import sys
import tomllib  # Python 3.11+ (dep-policy.yml は 3.12)
from datetime import date
from pathlib import Path

try:
    import yaml
except ImportError:
    print("error: PyYAML not installed — run: pip install pyyaml", file=sys.stderr)
    sys.exit(2)


# ---------------------------------------------------------------------------
# Readers
# ---------------------------------------------------------------------------

def _read_node_versions(repo_root: Path) -> dict[str, set[str]]:
    """Return {tool: {versions}} from all package.json dependencies (every file)."""
    versions: dict[str, set[str]] = {}
    for pkg in repo_root.rglob("package.json"):
        # skip node_modules
        if "node_modules" in pkg.parts:
            continue
        try:
            data = json.loads(pkg.read_text())
        except json.JSONDecodeError as e:
            # 黙って飛ばすと他が基準を満たせば no drift になる。異常終了(2)にする
            raise ValueError(f"invalid JSON in {pkg}: {e}") from e
        for section in ("devDependencies", "dependencies"):
            for name, ver in data.get(section, {}).items():
                # strip semver range prefix (^, ~, >=, v). 上限・除外・基準値を含まない
                # 下限 (<, <=, !=, >) は基準値と一致扱いにしないため、そのまま残す
                ver = ver.strip()
                keep = ver.startswith(("<", "!")) or (ver.startswith(">") and not ver.startswith(">="))
                cleaned = ver if keep else re.sub(r"^[\^~>=v]+", "", ver)
                versions.setdefault(name, set()).add(cleaned)
    return versions


def _read_python_versions(repo_root: Path) -> dict[str, set[str]]:
    """Return {tool: {versions}} from pyproject.toml dependencies / optional-deps."""
    versions: dict[str, set[str]] = {}
    ppt = repo_root / "pyproject.toml"
    if not ppt.exists():
        return versions
    data = tomllib.loads(ppt.read_text())
    proj = data.get("project", {})
    all_deps: list[str] = list(proj.get("dependencies", []))
    for opt_list in proj.get("optional-dependencies", {}).values():
        all_deps.extend(opt_list)
    for dep in all_deps:
        m = re.match(r"\s*([\w.\-]+)\s*(?:\[[^\]]*\])?\s*([><=!~^]+)\s*(.*)$", dep)
        if m:
            op, rest = m.group(2), m.group(3).strip()
            simple = re.fullmatch(r"([\d.]+)\s*(?:;.*)?", rest)
            if simple and (op == ">=" or not op.startswith(("<", "!", ">"))):
                ver = simple.group(1)
            else:
                # 上限・除外 (<, <=, !=)・> ・pre-release/local 接尾辞・複合指定 (,) は
                # 基準値と一致扱いにしないため、全体を残す
                ver = op + rest
            versions.setdefault(m.group(1), set()).add(ver)
    return versions


# ---------------------------------------------------------------------------
# Profile resolver
# ---------------------------------------------------------------------------

def _parse_profile_ref(ref: str) -> tuple[str, str]:
    """'node-t2@1' → ('node-t2', '1')"""
    if "@" in ref:
        name, ver = ref.rsplit("@", 1)
        return name, ver
    return ref, "1"


def _load_profile(policy_dir: Path, name: str) -> dict:
    path = policy_dir / "profiles" / f"{name}.yaml"
    if not path.exists():
        print(f"error: profile not found: {path}", file=sys.stderr)
        sys.exit(2)
    return yaml.safe_load(path.read_text()) or {}


# ---------------------------------------------------------------------------
# Drift check
# ---------------------------------------------------------------------------

def _ecosystem(profile_name: str) -> str:
    if "node" in profile_name:
        return "node"
    if "py" in profile_name:  # "python" も含む
        return "python"
    return "unknown"


def check(repo_root: Path, policy_dir: Path) -> int:
    dep_policy_file = repo_root / "dep-policy.yaml"
    if not dep_policy_file.exists():
        print("dep-policy.yaml not found — skip drift check")
        return 0

    config = yaml.safe_load(dep_policy_file.read_text()) or {}
    profile_ref = config.get("dependency_profile")
    if not profile_ref:
        print("dep-policy.yaml: dependency_profile not set — skip")
        return 0

    overrides = config.get("overrides", {}) or {}
    profile_name, profile_ver = _parse_profile_ref(profile_ref)
    profile = _load_profile(policy_dir, profile_name)

    # @版 は profile ファイルの version と一致しなければならない
    if str(profile.get("version", "1")) != profile_ver:
        print(
            f"[dep-policy] profile version mismatch: {profile_ref} "
            f"(profile file has version {profile.get('version', '1')})"
        )
        return 1

    eco = _ecosystem(profile_name)
    if eco == "node":
        actual = _read_node_versions(repo_root)
    elif eco == "python":
        actual = _read_python_versions(repo_root)
    else:
        actual = {}

    baseline_tools: dict[str, str] = profile.get("tools", {}) or {}

    print(f"[dep-policy] profile: {profile_ref}")

    drift_count = 0
    expired_count = 0
    today = date.today()

    for tool, baseline_ver in baseline_tools.items():
        override = overrides.get(tool)
        found = sorted(actual.get(tool, set()))
        actual_ver = ", ".join(found) if found else "—"

        # override があれば、その版を「期待する実際の版」にする
        expected = str(override.get("version", "")) if override else str(baseline_ver)
        if not found:
            status = "missing"
        elif any(v != expected for v in found):
            status = "DRIFT"
        else:
            status = "ok"
        if status != "ok":
            drift_count += 1

        if not override:
            print(f"  {tool:<20} baseline={baseline_ver}  actual={actual_ver}  {status}")
            continue

        reason = override.get("reason", "(no reason)")
        expires_raw = override.get("expires")
        issue = override.get("related_issue", "")
        expired = False
        if expires_raw:
            try:
                exp_date = date.fromisoformat(str(expires_raw))
            except ValueError:
                print(
                    f"error: {tool}: invalid expires '{expires_raw}' (YYYY-MM-DD)",
                    file=sys.stderr,
                )
                return 2
            if today > exp_date:
                expired = True
                expired_count += 1

        tag = "EXPIRED" if expired else "override"
        print(
            f"  {tool:<20} baseline={baseline_ver}  override={expected}  "
            f"actual={actual_ver}  [{tag}] {status}"
        )
        print(f"    reason: {reason}")
        if expires_raw:
            marker = " ← EXPIRED" if expired else ""
            print(f"    expires: {expires_raw}{marker}")
        if issue:
            print(f"    issue: {issue}")

    # profile の tools に無い名前の override も expires を検査する(打ち間違い・profile から外れた tool)
    for tool, override in overrides.items():
        if tool in baseline_tools or not isinstance(override, dict):
            continue
        expires_raw = override.get("expires")
        print(f"  {tool:<20} override not in profile tools (unused)")
        if not expires_raw:
            continue
        try:
            exp_date = date.fromisoformat(str(expires_raw))
        except ValueError:
            print(
                f"error: {tool}: invalid expires '{expires_raw}' (YYYY-MM-DD)",
                file=sys.stderr,
            )
            return 2
        if today > exp_date:
            expired_count += 1
            print(f"    expires: {expires_raw} ← EXPIRED")
        else:
            print(f"    expires: {expires_raw}")

    print()
    if drift_count == 0 and expired_count == 0:
        print("result: no drift")
        return 0
    if expired_count > 0:
        print(f"result: {drift_count} drift, {expired_count} expired override(s)")
        return 1
    print(f"result: {drift_count} drift")
    return 1


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def main() -> None:
    parser = argparse.ArgumentParser(description="dep-policy drift detection")
    parser.add_argument(
        "--repo-root",
        default=".",
        help="Path to the repository root (default: CWD)",
    )
    parser.add_argument(
        "--policy-dir",
        default=None,
        help="Path to dependency-policy/ dir (default: <script>/../dependency-policy/)",
    )
    args = parser.parse_args()

    repo_root = Path(args.repo_root).resolve()
    if args.policy_dir:
        policy_dir = Path(args.policy_dir).resolve()
    else:
        policy_dir = (Path(__file__).parent.parent / "dependency-policy").resolve()

    if not policy_dir.exists():
        print(f"error: policy dir not found: {policy_dir}", file=sys.stderr)
        sys.exit(2)

    try:
        rc = check(repo_root, policy_dir)
    except Exception as e:  # 異常終了は drift(1) と区別して 2
        print(f"error: {type(e).__name__}: {e}", file=sys.stderr)
        sys.exit(2)
    sys.exit(rc)


if __name__ == "__main__":
    main()
