import base64
import io

import pytest
from PIL import Image

from wearwise_api import images
from wearwise_api.schema import normalise

from .conftest import photo_b64


def test_normalise_coerces_to_vocabulary():
    tags = normalise({
        "is_clothing": True, "name": "  Navy   linen shirt ", "category": "jumper",
        "colours": ["Navy", "navy", "teal", "white"], "pattern": "Striped",
        "formality": 9, "warmth": "0", "seasons": ["summer", "autumn", "winter", "spring"],
        "brand": "", "size": "M", "material": None, "confidence": "certain",
    })
    assert tags.name == "Navy linen shirt"
    assert tags.category == "top"
    assert tags.colours == ["navy", "white"]
    assert tags.pattern == "striped"
    assert (tags.formality, tags.warmth) == (5, 1)
    assert tags.seasons == []  # all four = all year
    assert tags.brand is None and tags.size == "M"
    assert tags.confidence == "medium"


def test_normalise_survives_empty_answer():
    tags = normalise({})
    assert tags.name == "New item" and tags.category == "top" and tags.formality == 3


def test_prepare_shrinks_and_strips_metadata():
    img = Image.new("RGB", (3000, 2000), (200, 10, 10))
    exif = Image.Exif()
    exif[0x8825] = {2: (33.0, 51.0, 0.0)}  # GPS
    buf = io.BytesIO()
    img.save(buf, format="JPEG", exif=exif)
    out = images.prepare(base64.b64encode(buf.getvalue()).decode())
    result = Image.open(io.BytesIO(out))
    assert max(result.size) == 1024
    assert result.format == "JPEG"
    assert not result.getexif()


def test_prepare_flattens_transparency_and_accepts_data_url():
    png = photo_b64(mode="RGBA", fmt="PNG", colour=(0, 0, 0))
    out = images.prepare("data:image/png;base64," + png)
    assert Image.open(io.BytesIO(out)).mode == "RGB"


@pytest.mark.parametrize("bad", ["not base64!!", base64.b64encode(b"hello").decode(), photo_b64(size=(10, 10))])
def test_prepare_rejects_bad_input(bad):
    with pytest.raises(images.BadImage):
        images.prepare(bad)
