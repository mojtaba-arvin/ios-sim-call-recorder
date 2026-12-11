from __future__ import annotations

import json
import struct
import zlib
from pathlib import Path


def _png_chunk(kind: bytes, payload: bytes) -> bytes:
    checksum = zlib.crc32(kind + payload) & 0xFFFFFFFF
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", checksum)


def _write_neutral_test_icon(path: Path) -> None:
    width = height = 1024
    row = b"\x00" + bytes((112, 112, 112)) * width
    raw = row * height
    png = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + _png_chunk(b"IDAT", zlib.compress(raw, level=9))
        + _png_chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def create_test_brand_assets(repository_root: Path) -> Path:
    resources = repository_root / "Apps" / "Ghif" / "Resources"
    catalog = resources / "BrandAssets.xcassets"
    iconset = catalog / "GhifAppIcon.appiconset"
    marker = resources / ".ghif-test-brand-assets"

    if catalog.exists():
        if (iconset / "Contents.json").is_file() and (iconset / "GhifAppIcon.png").is_file():
            return catalog
        raise FileExistsError(
            "Existing Ghif asset catalog is incomplete; refusing to overwrite owner-supplied assets."
        )

    iconset.mkdir(parents=True, exist_ok=True)
    (catalog / "Contents.json").write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n",
        encoding="utf-8",
    )
    (iconset / "Contents.json").write_text(
        json.dumps(
            {
                "images": [
                    {
                        "filename": "GhifAppIcon.png",
                        "idiom": "universal",
                        "platform": "ios",
                        "size": "1024x1024",
                    }
                ],
                "info": {"author": "xcode", "version": 1},
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    _write_neutral_test_icon(iconset / "GhifAppIcon.png")
    marker.write_text("CI-only neutral test fixture; never distribute.\n", encoding="utf-8")
    return catalog


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2]
    output = create_test_brand_assets(root)
    print(f"Created test-only Ghif asset catalog at {output}")
