#!/usr/bin/env python3
"""Start prebuilt GHif/VoxPipe services and verify the real product backend."""

from __future__ import annotations

import os
import sys
from pathlib import Path


def main() -> int:
    ghif_root = Path(os.environ.get("GHIF_PRODUCT_CHECKOUT", "ghif")).resolve()
    scripts = ghif_root / "scripts"
    if not (scripts / "product_dev.py").is_file():
        raise SystemExit("Pinned GHif product_dev.py checkout is missing.")
    sys.path.insert(0, str(scripts))
    import product_dev

    values = product_dev.write_environment_file()
    product_dev.compose("up", "--detach", "--no-build", "--wait", "--wait-timeout", "240")
    product_dev.wait_for_api(timeout_seconds=180)
    account_id, device_id, _access_token = product_dev.provision_test_identity()
    if account_id == values["VOXPIPE_TENANT_ID"]:
        raise SystemExit("GHif account and VoxPipe tenant identifiers must remain independent.")
    print("Integrated GHif API and VoxPipe backend are healthy; disposable OTP identity provisioned.", flush=True)
    print("No OTP, access token, refresh token, service credential, or account identifier was printed.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
