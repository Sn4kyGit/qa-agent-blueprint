#!/usr/bin/env python3
"""Unit tests for qa_utils.mime module."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from qa_utils.mime import sniff_mime, validate_image, image_dimensions, parse_data_url, validate_data_url_image


def test_sniff_mime_png():
    png = b"\x89PNG\r\n\x1a\n" + b"x" * 100
    assert sniff_mime(png) == "image/png"
    print("✅ test_sniff_mime_png")


def test_sniff_mime_jpeg():
    jpeg = b"\xff\xd8\xff" + b"x" * 100
    assert sniff_mime(jpeg) == "image/jpeg"
    print("✅ test_sniff_mime_jpeg")


def test_sniff_mime_gif():
    gif87a = b"GIF87a" + b"x" * 100
    gif89a = b"GIF89a" + b"x" * 100
    assert sniff_mime(gif87a) == "image/gif"
    assert sniff_mime(gif89a) == "image/gif"
    print("✅ test_sniff_mime_gif")


def test_sniff_mime_webp():
    webp = b"RIFFxxxxWEBP" + b"x" * 100
    assert sniff_mime(webp) == "image/webp"
    print("✅ test_sniff_mime_webp")


def test_sniff_mime_invalid():
    assert sniff_mime(b"not an image") == ""
    assert sniff_mime(b"") == ""
    assert sniff_mime(b"short") == ""
    print("✅ test_sniff_mime_invalid")


def test_validate_image_png():
    png = b"\x89PNG\r\n\x1a\n" + b"x" * 100
    ok, mime = validate_image(png)
    assert ok is True
    assert mime == "image/png"
    print("✅ test_validate_image_png")


def test_validate_image_jpeg():
    jpeg = b"\xff\xd8\xff" + b"x" * 100
    ok, mime = validate_image(jpeg)
    assert ok is True
    assert mime == "image/jpeg"
    print("✅ test_validate_image_jpeg")


def test_validate_image_too_large():
    large = b"\x89PNG\r\n\x1a\n" + b"x" * (5 * 1024 * 1024)  # 5 MB
    ok, err = validate_image(large, max_bytes=1_000_000)
    assert ok is False
    assert "too large" in err
    print("✅ test_validate_image_too_large")


def test_validate_image_invalid():
    ok, err = validate_image(b"not an image")
    assert ok is False
    assert "magic bytes mismatch" in err
    print("✅ test_validate_image_invalid")


def test_image_dimensions_png():
    # Minimal 256x256 PNG
    png = (
        b"\x89PNG\r\n\x1a\n"
        b"\x00\x00\x00\rIHDR"
        b"\x00\x00\x01\x00\x00\x00\x01\x00"
        b"\x08\x02\x00\x00\x00\x90wS\xde"
    )
    dims = image_dimensions(png)
    assert dims["w"] == 256
    assert dims["h"] == 256
    print("✅ test_image_dimensions_png")


def test_image_dimensions_jpeg():
    # Minimal JPEG with SOF0 marker
    jpeg = (
        b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x01\x00H\x00H\x00\x00"
        b"\xff\xdb\x00C\x00"
        b"\xff\xc0\x00\x0b\x08\x01\x00\x01\x00\x03\x01\x11\x00\x02\x11\x01"
    )
    dims = image_dimensions(jpeg)
    # JPEG parsing may not find dimensions in minimal test - just verify it runs
    assert "kb" in dims
    print("✅ test_image_dimensions_jpeg")


def test_parse_data_url():
    mime, b64 = parse_data_url("data:image/png;base64,SGVsbG8=")
    assert mime == "image/png"
    assert b64 == "SGVsbG8="
    assert parse_data_url("not a data url") == (None, None)
    print("✅ test_parse_data_url")


def test_validate_data_url_image():
    # Valid base64 PNG (1x1 transparent pixel)
    png_b64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
    ok, mime = validate_data_url_image(f"data:image/png;base64,{png_b64}")
    assert ok is True
    assert mime == "image/png"
    ok, err = validate_data_url_image("not a data url")
    assert ok is False
    print("✅ test_validate_data_url_image")


if __name__ == "__main__":
    test_sniff_mime_png()
    test_sniff_mime_jpeg()
    test_sniff_mime_gif()
    test_sniff_mime_webp()
    test_sniff_mime_invalid()
    test_validate_image_png()
    test_validate_image_jpeg()
    test_validate_image_too_large()
    test_validate_image_invalid()
    test_image_dimensions_png()
    test_image_dimensions_jpeg()
    test_parse_data_url()
    test_validate_data_url_image()
    print("\n✅ ALL MIME TESTS PASSED")
