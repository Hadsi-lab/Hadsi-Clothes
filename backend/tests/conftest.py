import base64
import io

import pytest
from PIL import Image


def photo_b64(size=(400, 600), colour=(20, 30, 80), mode="RGB", fmt="JPEG") -> str:
    img = Image.new(mode, size, colour if mode == "RGB" else colour + (128,))
    buf = io.BytesIO()
    img.save(buf, format=fmt)
    return base64.b64encode(buf.getvalue()).decode()


@pytest.fixture
def photo():
    return photo_b64()
