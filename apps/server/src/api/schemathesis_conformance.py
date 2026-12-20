#!/usr/bin/env python3
"""Schemathesis conformance run for the frozen HTTP/JSON contracts.

Bundles .contracts/api/openapi.yaml with Redocly (Schemathesis cannot see
parameters behind the per-operation $ref files), then runs the coverage
phase against a running server with status-code and response-schema
checks. Accepted failures live in the committed baseline beside this
script (schemathesis-baseline.json): every entry names one operation of
C-001..C-052 that is not implemented yet. Nothing is skipped silently --
operations not in the baseline must pass, baseline entries that stop
reproducing are pruned, and this script prints the covered operations
with their contract ids on every run.

Usage:
    CONTRACT_BASE_URL=http://127.0.0.1:3000 python3 schemathesis_conformance.py

Set CONTRACT_CONFORMANCE_UPDATE=1 to record the current failures into
the baseline (after implementing or changing operations), then commit
the baseline diff. Requires `schemathesis` on PATH (or uvx); install
with e.g. `uvx schemathesis` / `pip install schemathesis`.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

SCHEMATHESIS_PIN = "4.36.4"
BASELINE = Path(__file__).resolve().with_name("schemathesis-baseline.json")
ROOT = Path(__file__).resolve().parents[4]
SPEC = ROOT / ".contracts" / "api" / "openapi.yaml"


def redocly_args() -> list[str]:
    local = ROOT / "apps" / "server" / "node_modules" / ".bin" / "redocly"
    if local.exists():
        return [str(local)]
    return ["npx", "--yes", "@redocly/cli"]


def schemathesis_args() -> list[str]:
    override = os.environ.get("SCHEMATHESIS_BIN")
    if override:
        return [override]
    on_path = shutil.which("schemathesis")
    if on_path:
        return [on_path]
    uvx = shutil.which("uvx")
    if uvx:
        return [uvx, f"schemathesis=={SCHEMATHESIS_PIN}"]
    print(
        "error: schemathesis not found. Install it (pip install schemathesis "
        "or uvx schemathesis), or set SCHEMATHESIS_BIN.",
        file=sys.stderr,
    )
    raise SystemExit(2)


def contract_ids_by_operation() -> dict[tuple[str, str], str]:
    """Map (METHOD, path) -> C-### from the root spec's path $refs."""
    mapping: dict[tuple[str, str], str] = {}
    path = method = None
    for line in SPEC.read_text().splitlines():
        m = re.match(r"^  (/\S*):$", line)
        if m:
            path = m.group(1)
            continue
        m = re.match(r"^    (get|post|put|patch|delete):$", line)
        if m and path:
            method = m.group(1).upper()
            continue
        m = re.search(r"\$ref: \./paths/(C-\d+)-", line)
        if m and path and method:
            mapping[(method, path)] = m.group(1)
    return mapping


def preflight(base_url: str) -> None:
    try:
        with urllib.request.urlopen(f"{base_url}/healthz", timeout=5) as resp:
            if resp.status >= 500:
                raise urllib.error.URLError(f"healthz answered {resp.status}")
    except Exception as exc:  # noqa: BLE001 - report and stop either way
        print(
            f"error: server not reachable at {base_url} ({exc}).\n"
            "Start it first, e.g. `pnpm --filter @envoy/server dev`, or set "
            "CONTRACT_BASE_URL to a running Core Service.",
            file=sys.stderr,
        )
        raise SystemExit(2) from exc


def main() -> int:
    base_url = os.environ.get("CONTRACT_BASE_URL", "http://127.0.0.1:3000").rstrip("/")
    update = os.environ.get("CONTRACT_CONFORMANCE_UPDATE") == "1"
    if not BASELINE.exists() and not update:
        print(
            f"error: baseline missing at {BASELINE}. Create it with "
            "CONTRACT_CONFORMANCE_UPDATE=1 against the current server, then commit it.",
            file=sys.stderr,
        )
        return 2

    preflight(base_url)

    with tempfile.TemporaryDirectory() as tmp:
        bundled = Path(tmp) / "openapi.bundled.yaml"
        bundle = subprocess.run(
            [*redocly_args(), "bundle", str(SPEC), "-o", str(bundled)],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        if bundle.returncode != 0:
            print(bundle.stdout[-2000:], bundle.stderr[-2000:], file=sys.stderr)
            print("error: Redocly bundle failed; see above.", file=sys.stderr)
            return 2

        args = [
            *schemathesis_args(),
            "run",
            str(bundled),
            "-u",
            base_url,
            "--phases",
            "coverage",
            "--max-examples",
            "1",
            "--generation-deterministic",
            "-c",
            "status_code_conformance,response_schema_conformance",
            "--baseline",
            str(BASELINE),
        ]
        if update:
            args.append("--baseline-update")
        else:
            args.append("--baseline-prune")
        print(f"schemathesis: {' '.join(args)}")
        result = subprocess.run(args, cwd=ROOT, check=False)

    # Report which operations the baseline covers, tied to contract ids.
    if BASELINE.exists():
        entries = json.loads(BASELINE.read_text()).get("entries", [])
        covered: dict[str, set[str]] = {}
        for entry in entries:
            covered.setdefault(entry["operation"], set()).add(entry["check"])
        by_op = contract_ids_by_operation()
        print(f"\nKnown-failure baseline: {len(entries)} entries across {len(covered)} operations:")
        stale = []
        for operation in sorted(covered):
            parts = operation.split(" ", 1)
            contract = by_op.get((parts[0], parts[1])) if len(parts) == 2 else None
            if contract is None:
                stale.append(operation)
            print(f"  {contract or 'UNKNOWN'}  {operation}  ({len(covered[operation])} checks)")
        if stale:
            print(
                "error: baseline names operations not in the frozen spec; "
                "regenerate it with CONTRACT_CONFORMANCE_UPDATE=1.",
                file=sys.stderr,
            )
            return 2
        if covered:
            print(
                "These operations are the known failures (not yet implemented). "
                "Implementing one prunes its entries; commit the pruned baseline."
            )

    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
