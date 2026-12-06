"""Decode, check and shrink uploaded photos before they go to a model.

Re-encoding also drops EXIF metadata, so GPS location and camera details in
the user's photos never leave this server."""

from __future__ import annotations

import base64
import binascii
import io

from PIL import Image, ImageOps, UnidentifiedImageError

MAX_SIDE = 1024
MAX_UPLOAD_BYTES = 6 * 1024 * 1024
MIN_SIDE = 32


class BadImage(ValueError):
    pass


def prepare(b64: str, max_side: int = MAX_SIDE) -> bytes:
    """Base64 photo in, JPEG bytes out (max 1024 px by default, no metadata)."""
    if "," in b64[:100] and b64.startswith("data:"):
        b64 = b64.split(",", 1)[1]
    try:
        raw = base64.b64decode(b64, validate=True)
    except (binascii.Error, ValueError) as e:
        raise BadImage("A photo isn't valid base64.") from e
    if len(raw) > MAX_UPLOAD_BYTES:
        raise BadImage("A photo is larger than 6 MB.")
    try:
        img = Image.open(io.BytesIO(raw))
        img.load()
    except (UnidentifiedImageError, OSError) as e:
        raise BadImage("A photo couldn't be read as an image.") from e
    if min(img.size) < MIN_SIDE:
        raise BadImage("A photo is too small.")

    img = ImageOps.exif_transpose(img)  # honour phone rotation before EXIF is dropped
    if img.mode not in ("RGB", "L"):
        background = Image.new("RGB", img.size, (255, 255, 255))
        rgba = img.convert("RGBA")
        background.paste(rgba, mask=rgba.split()[-1])
        img = background
    img.thumbnail((max_side, max_side))
    out = io.BytesIO()
    img.convert("RGB").save(out, format="JPEG", quality=85, optimize=True)
    return out.getvalue()
