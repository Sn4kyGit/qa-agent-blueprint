"""Image MIME sniffing — validate images by magic bytes, not extension.

Adapted from Microsoft FreeHand (MIT License).
FreeHand source: https://github.com/microsoft/FreeHand/blob/main/src/freehand/runtime/providers.py#L1344

Prevents API 400 errors when a truncated download, HTML error page, or placeholder
is passed as an image — the extension lies, magic bytes don't.
"""

from __future__ import annotations
from typing import Optional, Tuple


# ─── Magic byte signatures ──────────────────────────────────────────────────────
MAGIC = {
    "image/png":  b"\x89PNG\r\n\x1a\n",
    "image/jpeg": b"\xff\xd8\xff",
    "image/gif":  (b"GIF87a", b"GIF89a"),
    "image/webp": b"RIFF????WEBP",  # checked specially
}


def sniff_mime(data: bytes) -> str:
    """
    Return MIME type from magic bytes, or "" if not a supported image.
    Supported: PNG, JPEG, GIF, WebP.
    """
    if len(data) < 12:
        return ""
    if data[:8] == MAGIC["image/png"]:
        return "image/png"
    if data[:3] == MAGIC["image/jpeg"]:
        return "image/jpeg"
    if data[:6] in MAGIC["image/gif"]:
        return "image/gif"
    if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return ""


def validate_image(data: bytes, max_bytes: int = 4_000_000) -> Tuple[bool, str]:
    """
    Validate image data. Returns (ok, mime_or_error).
    - ok=True, mime="image/png" etc. on success
    - ok=False, mime="error message" on failure
    """
    if not data:
        return False, "empty data"
    if len(data) > max_bytes:
        return False, f"image too large ({len(data)} bytes > {max_bytes})"
    mime = sniff_mime(data)
    if not mime:
        return False, "not a valid PNG/JPEG/GIF/WebP (magic bytes mismatch)"
    return True, mime


def image_dimensions(data: bytes) -> dict[str, int]:
    """Extract width/height from image header if available. Returns dict with kb, w, h."""
    out = {"kb": len(data) * 3 // 4 // 1024}  # rough base64 size
    try:
        head = data[:87_384]  # enough for JPEG SOF, PNG IHDR, GIF header
        if head[:8] == MAGIC["image/png"] and len(head) >= 24:
            import struct
            out["w"], out["h"] = struct.unpack(">II", head[16:24])
        elif head[:6] in MAGIC["image/gif"]:
            out["w"], out["h"] = int.from_bytes(head[6:8], "little"), int.from_bytes(head[8:10], "little")
        elif head[:3] == MAGIC["image/jpeg"]:
            i = 2
            while i + 9 < len(head) and head[i] == 0xFF:
                marker, length = head[i + 1], int.from_bytes(head[i + 2:i + 4], "big")
                if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
                    out["h"], out["w"] = int.from_bytes(head[i + 5:i + 7], "big"), int.from_bytes(head[i + 7:i + 9], "big")
                    break
                i += 2 + length
    except Exception:
        pass
    return out


# ─── Data URL helpers ───────────────────────────────────────────────────────────
def parse_data_url(url: str) -> Tuple[Optional[str], Optional[str]]:
    """Parse data: URL → (media_type, base64_data) or (None, None)."""
    if not url.startswith("data:") or ";base64," not in url:
        return None, None
    head, data = url[5:].split(";base64,", 1)
    return head, data


def validate_data_url_image(url: str, max_bytes: int = 4_000_000) -> Tuple[bool, str]:
    """Validate a data: URL image. Returns (ok, mime_or_error)."""
    mime, b64 = parse_data_url(url)
    if not mime or not b64:
        return False, "not a valid data: URL with base64 image"
    try:
        import base64
        data = base64.b64decode(b64)
    except Exception:
        return False, "invalid base64"
    return validate_image(data, max_bytes)