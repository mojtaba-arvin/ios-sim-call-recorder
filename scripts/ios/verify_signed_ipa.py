#!/usr/bin/env python3
"""Fail-closed verification for an App Store Connect signed iOS IPA.

Uses only the Python standard library. macOS security/codesign/openssl commands
are invoked only by the real-artifact path; validate_signing_metadata is pure
and is exercised with deterministic fixtures on every supported CI runner.
"""

from __future__ import annotations

import argparse
import datetime as dt
import fnmatch
import hashlib
import json
import plistlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any


class VerificationError(ValueError):
    """An artifact or signing input failed a release invariant."""


def _utc(value: dt.datetime) -> dt.datetime:
    if not isinstance(value, dt.datetime):
        raise VerificationError("certificate/profile validity date is malformed")
    if value.tzinfo is None:
        return value.replace(tzinfo=dt.timezone.utc)
    return value.astimezone(dt.timezone.utc)


def _require(condition: bool, message: str) -> None:
    if not condition:
        raise VerificationError(message)


def _profile_value_matches(allowed: Any, actual: Any) -> bool:
    if isinstance(allowed, str) and isinstance(actual, str):
        return fnmatch.fnmatchcase(actual, allowed)
    if isinstance(allowed, list) and isinstance(actual, list):
        return all(
            any(_profile_value_matches(candidate, item) for candidate in allowed)
            for item in actual
        )
    if isinstance(allowed, dict) and isinstance(actual, dict):
        return all(
            key in allowed and _profile_value_matches(allowed[key], value)
            for key, value in actual.items()
        )
    return allowed == actual


def validate_signing_metadata(
    profile: dict[str, Any],
    certificate: dict[str, Any],
    signed_entitlements: dict[str, Any] | None,
    *,
    team_id: str,
    bundle_id: str,
    now: dt.datetime | None = None,
) -> None:
    """Validate normalized certificate/profile/signature metadata."""
    instant = _utc(now or dt.datetime.now(dt.timezone.utc))
    _require(bool(re.fullmatch(r"[A-Z0-9]{10}", team_id)), "invalid expected Team ID")
    _require(bool(bundle_id) and "." in bundle_id, "invalid expected bundle identifier")

    for key in ("not_before", "not_after", "team_id", "sha256_fingerprint", "chain_valid", "common_name"):
        _require(key in certificate, f"certificate metadata missing {key}")
    not_before = _utc(certificate["not_before"])
    not_after = _utc(certificate["not_after"])
    _require(certificate["chain_valid"] is True, "certificate chain validation failed")
    _require(not_before <= instant < not_after, "distribution certificate is not currently valid")
    _require(certificate["team_id"] == team_id, "certificate Team ID does not match expected Team ID")
    _require(certificate["common_name"].startswith("Apple Distribution:"), "certificate is not an Apple Distribution identity")
    fingerprint = str(certificate["sha256_fingerprint"]).replace(":", "").lower()
    _require(bool(re.fullmatch(r"[0-9a-f]{64}", fingerprint)), "malformed certificate SHA-256 fingerprint")

    for key in ("CreationDate", "ExpirationDate", "TeamIdentifier", "ApplicationIdentifierPrefix", "Platform", "Entitlements", "DeveloperCertificates"):
        _require(key in profile, f"provisioning profile missing {key}")
    created = _utc(profile["CreationDate"])
    expires = _utc(profile["ExpirationDate"])
    _require(created <= instant < expires, "provisioning profile is not currently valid")
    _require(isinstance(profile["TeamIdentifier"], list), "provisioning profile TeamIdentifier is malformed")
    _require(isinstance(profile["ApplicationIdentifierPrefix"], list), "provisioning profile ApplicationIdentifierPrefix is malformed")
    _require(team_id in profile["TeamIdentifier"], "provisioning profile Team ID mismatch")
    _require(team_id in profile["ApplicationIdentifierPrefix"], "provisioning profile application prefix mismatch")
    _require(isinstance(profile["Platform"], list) and "iOS" in profile["Platform"], "provisioning profile is not for iOS")
    expected_app_id = f"{team_id}.{bundle_id}"
    profile_entitlements = profile["Entitlements"]
    _require(isinstance(profile_entitlements, dict), "provisioning profile entitlements are malformed")
    _require(profile_entitlements.get("application-identifier") == expected_app_id, "provisioning profile application identifier mismatch")
    _require(profile_entitlements.get("com.apple.developer.team-identifier") == team_id, "provisioning profile team entitlement mismatch")
    _require(profile_entitlements.get("get-task-allow") is False, "provisioning profile is not distribution-signed")
    _require(not profile.get("ProvisionedDevices"), "App Store profile unexpectedly contains a device allowlist")
    _require(profile.get("ProvisionsAllDevices") is not True, "enterprise provisioning profile is not accepted for App Store Connect")

    developer_certificates = profile["DeveloperCertificates"]
    _require(isinstance(developer_certificates, list) and bool(developer_certificates), "provisioning profile contains no developer certificates")
    allowed_fingerprints = {
        hashlib.sha256(bytes(item)).hexdigest().lower()
        for item in developer_certificates
        if isinstance(item, (bytes, bytearray))
    }
    # The fixture path may provide normalized hashes; production uses DER bytes.
    allowed_fingerprints.update(
        str(item).replace(":", "").lower()
        for item in developer_certificates
        if isinstance(item, str)
    )
    _require(fingerprint in allowed_fingerprints, "distribution certificate is not listed in provisioning profile")

    if signed_entitlements is not None:
        _require(isinstance(signed_entitlements, dict), "signed app entitlements are malformed")
        _require(signed_entitlements.get("application-identifier") == expected_app_id, "signed app application identifier mismatch")
        _require(signed_entitlements.get("com.apple.developer.team-identifier") == team_id, "signed app Team ID mismatch")
        _require(signed_entitlements.get("get-task-allow") is False, "signed app is not distribution-signed")
        for key, value in signed_entitlements.items():
            _require(key in profile_entitlements, f"signed entitlement is not allowed by profile: {key}")
            _require(
                _profile_value_matches(profile_entitlements[key], value),
                f"signed entitlement exceeds provisioning profile: {key}",
            )


def _run(command: list[str], *, capture: bool = True) -> subprocess.CompletedProcess[str]:
    try:
        return subprocess.run(
            command,
            check=True,
            text=True,
            stdout=subprocess.PIPE if capture else None,
            stderr=subprocess.PIPE if capture else None,
        )
    except (OSError, subprocess.CalledProcessError) as error:
        detail = ""
        if isinstance(error, subprocess.CalledProcessError):
            detail = (error.stderr or error.stdout or "").strip()
        raise VerificationError(f"command failed: {Path(command[0]).name}: {detail or error}") from error


def _parse_openssl_date(value: str) -> dt.datetime:
    return dt.datetime.strptime(value, "%b %d %H:%M:%S %Y %Z").replace(tzinfo=dt.timezone.utc)


def _certificate_metadata(certificate_pem: Path) -> tuple[dict[str, Any], bytes]:
    result = _run([
        "openssl", "x509", "-in", str(certificate_pem), "-noout", "-subject", "-issuer",
        "-startdate", "-enddate", "-fingerprint", "-sha256", "-nameopt", "RFC2253",
    ])
    lines = result.stdout.splitlines()
    fields = {line.split("=", 1)[0]: line.split("=", 1)[1] for line in lines if "=" in line}
    subject = fields.get("subject", "")
    common_name_match = re.search(r"(?:^|,)CN=([^,]+)", subject)
    team_match = re.search(r"(?:^|,)OU=([^,]+)", subject)
    _require(common_name_match is not None and team_match is not None, "certificate subject lacks CN or Team ID OU")
    fingerprint_line = next((line for line in lines if "fingerprint=" in line.lower()), "")
    fingerprint = fingerprint_line.split("=", 1)[1].replace(":", "").lower() if "=" in fingerprint_line else ""
    binary = subprocess.run(
        ["openssl", "x509", "-in", str(certificate_pem), "-outform", "DER"],
        check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
    ).stdout
    _require(hashlib.sha256(binary).hexdigest() == fingerprint, "OpenSSL certificate fingerprint mismatch")
    chain = subprocess.run(
        ["security", "verify-cert", "-c", str(certificate_pem), "-p", "codeSign"],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
    )
    metadata = {
        "common_name": common_name_match.group(1),
        "team_id": team_match.group(1),
        "not_before": _parse_openssl_date(fields["notBefore"]),
        "not_after": _parse_openssl_date(fields["notAfter"]),
        "sha256_fingerprint": fingerprint,
        "chain_valid": chain.returncode == 0,
    }
    return metadata, binary


def _decode_profile(profile_path: Path, output_path: Path) -> dict[str, Any]:
    _run(["security", "cms", "-D", "-i", str(profile_path), "-o", str(output_path)])
    try:
        with output_path.open("rb") as stream:
            profile = plistlib.load(stream)
    except (OSError, plistlib.InvalidFileException) as error:
        raise VerificationError(f"decoded provisioning profile is malformed: {error}") from error
    _require(isinstance(profile, dict), "decoded provisioning profile is not a dictionary")
    return profile


def _extract_signed_entitlements(app_path: Path) -> dict[str, Any]:
    result = _run(["codesign", "-d", "--entitlements", ":-", str(app_path)])
    payload = result.stdout.strip()
    if not payload.startswith("<?xml") and not payload.startswith("bplist"):
        marker = result.stderr.find("<?xml")
        payload = result.stderr[marker:].strip() if marker >= 0 else ""
    try:
        entitlements = plistlib.loads(payload.encode())
    except (ValueError, plistlib.InvalidFileException) as error:
        raise VerificationError(f"could not decode signed app entitlements: {error}") from error
    _require(isinstance(entitlements, dict), "signed app entitlements are not a dictionary")
    return entitlements


def _certificate_metadata_from_der(certificate_der_path: Path, temporary_path: Path) -> tuple[dict[str, Any], bytes]:
    pem_path = temporary_path / "ipa-signer.pem"
    _run(["openssl", "x509", "-inform", "DER", "-in", str(certificate_der_path), "-out", str(pem_path)])
    return _certificate_metadata(pem_path)


def _verify_app(app_path: Path, certificate_der: bytes, team_id: str, bundle_id: str) -> dict[str, Any]:
    info_path = app_path / "Info.plist"
    profile_path = app_path / "embedded.mobileprovision"
    _require(info_path.is_file(), "IPA app is missing Info.plist")
    _require(profile_path.is_file(), "IPA app is missing embedded.mobileprovision")
    try:
        with info_path.open("rb") as stream:
            info = plistlib.load(stream)
    except (OSError, plistlib.InvalidFileException) as error:
        raise VerificationError(f"app Info.plist is malformed: {error}") from error
    _require(info.get("CFBundleIdentifier") == bundle_id, "IPA bundle identifier mismatch")
    _require("iPhoneOS" in info.get("CFBundleSupportedPlatforms", []), "IPA is not an iPhoneOS app")
    executable_name = info.get("CFBundleExecutable")
    _require(isinstance(executable_name, str) and bool(executable_name), "IPA app executable metadata is missing")
    executable_path = app_path / executable_name
    _require(executable_path.is_file(), "IPA app executable is missing")
    _run(["lipo", "-verify_arch", "arm64", str(executable_path)])

    _run(["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(app_path)], capture=False)
    signed_entitlements = _extract_signed_entitlements(app_path)

    with tempfile.TemporaryDirectory(prefix="ios-ipa-signature-") as temporary:
        temporary_path = Path(temporary)
        profile = _decode_profile(profile_path, temporary_path / "profile.plist")
        _run(["codesign", "-d", "--extract-certificates", str(temporary_path), str(app_path)])
        signer_der_path = temporary_path / "codesign0"
        _require(signer_der_path.is_file(), "could not extract leaf signing certificate from app signature")
        signer_der = signer_der_path.read_bytes()
        _require(hashlib.sha256(signer_der).digest() == hashlib.sha256(certificate_der).digest(), "IPA signing identity differs from imported distribution certificate")
        certificate_metadata, _ = _certificate_metadata_from_der(signer_der_path, temporary_path)
        validate_signing_metadata(
            profile,
            certificate_metadata,
            signed_entitlements,
            team_id=team_id,
            bundle_id=bundle_id,
        )
        return {
            "verified_at_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
            "bundle_identifier": bundle_id,
            "platform": "iPhoneOS",
            "architecture": "arm64",
            "code_signature": "codesign --verify --deep --strict: passed",
            "certificate": {
                "common_name": certificate_metadata["common_name"],
                "team_id": certificate_metadata["team_id"],
                "sha256_fingerprint": certificate_metadata["sha256_fingerprint"],
                "not_before_utc": _utc(certificate_metadata["not_before"]).isoformat(),
                "not_after_utc": _utc(certificate_metadata["not_after"]).isoformat(),
                "chain_valid": certificate_metadata["chain_valid"],
                "matches_imported_identity": True,
            },
            "provisioning_profile": {
                "uuid": profile.get("UUID"),
                "name": profile.get("Name"),
                "team_identifiers": profile["TeamIdentifier"],
                "application_identifier": profile["Entitlements"]["application-identifier"],
                "platform": profile["Platform"],
                "created_utc": _utc(profile["CreationDate"]).isoformat(),
                "expires_utc": _utc(profile["ExpirationDate"]).isoformat(),
                "developer_certificate_matches": True,
                "entitlement_keys": sorted(profile["Entitlements"]),
            },
            "signed_entitlement_keys": sorted(signed_entitlements),
        }


def _write_report(report_path: Path | None, report: dict[str, Any]) -> None:
    if report_path is None:
        return
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\\n", encoding="utf-8")


def verify_app(
    app_path: Path,
    certificate_pem: Path,
    *,
    team_id: str,
    bundle_id: str,
    report_path: Path | None = None,
) -> None:
    certificate_metadata, certificate_der = _certificate_metadata(certificate_pem)
    report = _verify_app(app_path, certificate_der, team_id, bundle_id)
    _write_report(report_path, report)
    print(
        "Signed IPA verification passed: "
        f"bundle={bundle_id} team={team_id} "
        f"certificate_sha256={certificate_metadata['sha256_fingerprint']} "
        f"certificate_expires={_utc(certificate_metadata['not_after']).isoformat()}"
    )


def verify_profile_preflight(
    profile_path: Path,
    certificate_pem: Path,
    *,
    team_id: str,
    bundle_id: str,
    report_path: Path | None = None,
) -> None:
    certificate_metadata, _ = _certificate_metadata(certificate_pem)
    with tempfile.TemporaryDirectory(prefix="ios-profile-preflight-") as temporary:
        profile = _decode_profile(profile_path, Path(temporary) / "profile.plist")
        validate_signing_metadata(
            profile,
            certificate_metadata,
            None,
            team_id=team_id,
            bundle_id=bundle_id,
        )
    _write_report(report_path, {
        "verified_at_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "stage": "pre-archive-signing-inputs",
        "bundle_identifier": bundle_id,
        "certificate": {
            "common_name": certificate_metadata["common_name"],
            "team_id": certificate_metadata["team_id"],
            "sha256_fingerprint": certificate_metadata["sha256_fingerprint"],
            "not_before_utc": _utc(certificate_metadata["not_before"]).isoformat(),
            "not_after_utc": _utc(certificate_metadata["not_after"]).isoformat(),
            "chain_valid": certificate_metadata["chain_valid"],
        },
        "provisioning_profile": {
            "uuid": profile.get("UUID"),
            "name": profile.get("Name"),
            "team_identifiers": profile["TeamIdentifier"],
            "application_identifier": profile["Entitlements"]["application-identifier"],
            "platform": profile["Platform"],
            "created_utc": _utc(profile["CreationDate"]).isoformat(),
            "expires_utc": _utc(profile["ExpirationDate"]).isoformat(),
            "developer_certificate_matches": True,
            "entitlement_keys": sorted(profile["Entitlements"]),
        },
    })
    print(
        "Signing inputs passed preflight: "
        f"bundle={bundle_id} team={team_id} "
        f"certificate_sha256={certificate_metadata['sha256_fingerprint']} "
        f"profile_expires={_utc(profile['ExpirationDate']).isoformat()}"
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, help="Extracted .app directory from the exported IPA")
    parser.add_argument("--profile", type=Path, help="Provisioning profile for pre-archive validation")
    parser.add_argument("--certificate-pem", type=Path, required=True, help="Leaf Apple Distribution certificate in PEM format")
    parser.add_argument("--team-id", required=True)
    parser.add_argument("--bundle-id", default="com.mojtabaarvin.callrecorder")
    parser.add_argument("--report-path", type=Path, help="Write a sanitized JSON verification report")
    args = parser.parse_args(argv)
    try:
        _require(args.app is not None or args.profile is not None, "provide --app or --profile")
        if args.profile is not None:
            verify_profile_preflight(
                args.profile, args.certificate_pem, team_id=args.team_id,
                bundle_id=args.bundle_id, report_path=args.report_path,
            )
        if args.app is not None:
            verify_app(
                args.app, args.certificate_pem, team_id=args.team_id,
                bundle_id=args.bundle_id, report_path=args.report_path,
            )
    except (VerificationError, KeyError, TypeError, ValueError) as error:
        print(f"::error::{error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
