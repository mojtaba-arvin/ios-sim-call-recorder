#!/usr/bin/env python3
"""Resolve a concrete iOS Simulator recognized by both simctl and Xcode."""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

UUID_RE = re.compile(r"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")


def parse_simctl_devices(payload: dict[str, Any], simulator_name: str) -> dict[str, dict[str, Any]]:
    """Return available devices with the requested exact name, keyed by UDID."""
    matches: dict[str, dict[str, Any]] = {}
    for runtime, devices in payload.get("devices", {}).items():
        for device in devices:
            udid = str(device.get("udid", ""))
            if device.get("isAvailable") and device.get("name") == simulator_name and UUID_RE.fullmatch(udid):
                matches[udid] = {"name": simulator_name, "udid": udid, "runtime": runtime}
    return matches


def parse_xcode_destinations(output: str, simulator_name: str) -> dict[str, dict[str, str]]:
    """Return concrete Xcode destinations; generic placeholders are deliberately excluded."""
    matches: dict[str, dict[str, str]] = {}
    for line in output.splitlines():
        if "platform:iOS Simulator" not in line:
            continue
        fields = {}
        for part in line.strip().strip("{} ").split(","):
            if ":" in part:
                key, value = part.split(":", 1)
                fields[key.strip()] = value.strip()
        udid = fields.get("id", "")
        name = fields.get("name", "")
        if name == simulator_name and UUID_RE.fullmatch(udid):
            matches[udid] = {"name": name, "udid": udid, "os": fields.get("OS", "")}
    return matches


def _version_key(value: str) -> tuple[int, ...]:
    numbers = re.findall(r"\d+", value)
    return tuple(int(item) for item in numbers) if numbers else ()


def select_destination(
    simctl_payload: dict[str, Any],
    xcode_output: str,
    simulator_name: str,
    preferred_udid: str | None = None,
) -> dict[str, str]:
    """Select only a concrete device independently recognized by both tools."""
    simctl = parse_simctl_devices(simctl_payload, simulator_name)
    xcode = parse_xcode_destinations(xcode_output, simulator_name)
    candidates = [
        {**simctl[udid], **xcode[udid]}
        for udid in xcode
        if udid in simctl
    ]
    if preferred_udid:
        for candidate in candidates:
            if candidate["udid"] == preferred_udid:
                return candidate
        raise ValueError(
            f"Previously selected simulator {preferred_udid} is no longer available "
            "to both CoreSimulator and Xcode; refusing to silently switch devices."
        )
    if not candidates:
        raise ValueError(
            f"No concrete Xcode-valid iOS Simulator named {simulator_name!r} is available. "
            f"CoreSimulator candidates={len(simctl)}; Xcode concrete candidates={len(xcode)}."
        )
    candidates.sort(
        key=lambda item: (_version_key(item.get("OS", "")), _version_key(item.get("runtime", ""))),
        reverse=True,
    )
    return candidates[0]


def xcode_destination_command(project: str, scheme: str, configuration: str) -> list[str]:
    """Build a destination probe that cannot block on remote Swift package resolution."""
    return [
        "xcodebuild",
        "-showdestinations",
        "-disableAutomaticPackageResolution",
        "-skipPackageUpdates",
        "-project",
        project,
        "-scheme",
        scheme,
        "-configuration",
        configuration,
    ]


def run_command(command: list[str], timeout: int) -> str:
    result = subprocess.run(command, capture_output=True, text=True, timeout=timeout, check=False)
    output = (result.stdout or "") + "\n" + (result.stderr or "")
    if result.returncode:
        raise RuntimeError(
            f"Command failed ({result.returncode}): {' '.join(command[:3])}; "
            f"output={output[-4000:]}"
        )
    return output


def load_saved_destination(
    simctl_payload: dict[str, Any],
    simulator_name: str,
    selection_file: Path,
) -> dict[str, str]:
    """Reuse the pre-Docker Xcode-validated UUID without invoking Xcode again."""
    if not selection_file.is_file():
        raise ValueError(f"Simulator selection file is missing: {selection_file}")
    previous = json.loads(selection_file.read_text(encoding="utf-8"))
    if previous.get("name") != simulator_name:
        raise ValueError("Saved simulator selection name does not match the requested simulator.")
    udid = previous.get("udid")
    if not isinstance(udid, str) or not UUID_RE.fullmatch(udid):
        raise ValueError("Saved simulator selection contains an invalid UUID.")
    candidates = parse_simctl_devices(simctl_payload, simulator_name)
    if udid not in candidates:
        raise ValueError(
            f"Previously selected simulator {udid} is no longer available to CoreSimulator; "
            "refusing to silently switch devices."
        )
    return {**candidates[udid], "os": str(previous.get("os", ""))}


def resolve(args: argparse.Namespace) -> str:
    simctl_result = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "-j"],
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )
    if simctl_result.returncode:
        raise RuntimeError(
            "CoreSimulator device discovery failed "
            f"({simctl_result.returncode}): {(simctl_result.stderr or '')[-2000:]}"
        )
    simctl_payload = json.loads(simctl_result.stdout)
    selection_file = Path(args.selection_file)
    xcode_output = ""
    try:
        if args.reuse_selection:
            # The exact UUID was already accepted by both CoreSimulator and Xcode
            # before Docker startup. Recheck CoreSimulator here, then let the
            # immediately following xcodebuild -destination invocation perform
            # the final scheme-level destination validation.
            selected = load_saved_destination(simctl_payload, args.name, selection_file)
        else:
            xcode_output = run_command(
                [
                    "xcodebuild", "-showdestinations",
                    "-project", args.project,
                    "-scheme", args.scheme,
                    "-configuration", args.configuration,
                ],
                120,
            )
            selected = select_destination(simctl_payload, xcode_output, args.name)
    except ValueError as error:
        simctl_names = sorted(
            {
                str(device.get("name", ""))
                for devices in simctl_payload.get("devices", {}).values()
                for device in devices
                if device.get("isAvailable")
            }
        )
        xcode_lines = [
            line.strip()
            for line in xcode_output.splitlines()
            if "platform:iOS Simulator" in line
        ]
        print(f"Simulator destination error: {error}", file=sys.stderr)
        print(f"Requested simulator: {args.name}", file=sys.stderr)
        print(f"Available CoreSimulator device names: {simctl_names[:40]}", file=sys.stderr)
        if xcode_lines:
            print(f"Xcode iOS Simulator destinations: {xcode_lines[:40]}", file=sys.stderr)
        raise
    selection_file.parent.mkdir(parents=True, exist_ok=True)
    temporary = selection_file.with_suffix(selection_file.suffix + ".tmp")
    temporary.write_text(json.dumps(selected, sort_keys=True) + "\n", encoding="utf-8")
    temporary.replace(selection_file)
    print(selected["udid"])
    print(
        f"Validated Xcode destination: {selected['name']} "
        f"(iOS {selected.get('OS') or 'unknown'}, {selected['udid']})",
        file=sys.stderr,
    )
    return selected["udid"]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", default="CallRecorder.xcodeproj")
    parser.add_argument("--scheme", default="Ghif")
    parser.add_argument("--configuration", default="Ghif Debug")
    parser.add_argument("--name", default="iPhone 16")
    parser.add_argument("--selection-file", required=True)
    parser.add_argument("--reuse-selection", action="store_true")
    args = parser.parse_args()
    try:
        resolve(args)
    except (OSError, ValueError, RuntimeError, json.JSONDecodeError, subprocess.TimeoutExpired) as error:
        print(f"Unable to resolve a valid iOS Simulator destination: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
