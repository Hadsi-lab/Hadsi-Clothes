"""Pictures of the user wearing an outfit ("Show on me").

The user's own face and body photos, plus photos or descriptions of each
piece, go to an image model that edits from references. Nothing is stored."""

from __future__ import annotations

import base64
import hashlib
from typing import Any, Literal, Optional, Protocol

import openai
from pydantic import BaseModel, Field

from .providers.base import TaggingError as GenerationError

Pose = Literal["standing", "walking", "sitting", "leaning"]
Scene = Literal["studio", "street", "cafe", "park", "beach", "evening", "office"]
Angle = Literal["front", "three_quarter", "side", "back"]

POSES: dict[str, str] = {
    "standing": "standing naturally, relaxed posture, arms at their sides or one hand in a pocket",
    "walking": "walking mid-stride towards the camera, natural movement in the clothes",
    "sitting": "sitting comfortably on a chair or bench, legs crossed or relaxed, whole outfit visible",
    "leaning": "leaning casually against a wall, weight on one leg",
}
SCENES: dict[str, str] = {
    "studio": "a plain seamless white studio background with soft even lighting and a gentle floor shadow",
    "street": "a sunny city street with shopfronts, softly blurred background",
    "cafe": "a bright cafe with timber tables and plants, softly blurred background",
    "park": "a green park on a sunny afternoon, trees and grass, softly blurred background",
    "beach": "a beach promenade with sand and sea behind, late afternoon light",
    "evening": "an elegant evening venue with warm lights, softly blurred background",
    "office": "a modern light-filled office, softly blurred background",
}
ANGLES: dict[str, str] = {
    "front": "Camera faces the person straight on.",
    "three_quarter": "Camera at a three-quarter angle, the person turned about 45 degrees to their left.",
    "side": "Side profile: the person turned 90 degrees, seen fully from their side.",
    "back": "Seen from behind: the person faces away from the camera, showing the back of the outfit and their hair.",
}


class Piece(BaseModel):
    slot: str = Field(max_length=20)
    description: str = Field(min_length=1, max_length=120)
    colour: Optional[str] = Field(default=None, max_length=30)
    photo: Optional[str] = None  # base64, the user's own photo of the item


class TryOnRequest(BaseModel):
    person_photos: list[str] = Field(min_length=1, max_length=4)
    pieces: list[Piece] = Field(min_length=1, max_length=7)
    pose: Pose = "standing"
    scene: Scene = "studio"
    angle: Angle = "front"
    # An earlier picture of this outfit (normally the front view) so other angles match it.
    reference: Optional[str] = None
    height_cm: Optional[int] = Field(default=None, ge=90, le=230)
    consent: bool = Field(description="The user agreed to send their photos for this. Must be true.")


class TryOnResponse(BaseModel):
    image: str  # base64 JPEG, 1024x1536
    model: str


def build_prompt(req: TryOnRequest, n_person: int, garment_slots: list[int], has_reference: bool) -> str:
    lines = [
        "Create one photorealistic full-length fashion photo of the person shown in the reference photos, "
        "wearing exactly the outfit described below.",
        "",
        f"Images 1 to {n_person} show the person. Keep their face, skin tone, hair, body shape and proportions "
        "exactly as in those photos. Do not slim, enlarge, age, beautify or otherwise change them.",
    ]
    if req.height_cm:
        lines.append(f"They are about {req.height_cm} cm tall.")
    lines += ["", "Outfit (every piece below, and no other clothing or accessories):"]
    for i, p in enumerate(req.pieces):
        colour = f" ({p.colour})" if p.colour and p.colour.lower() not in p.description.lower() else ""
        photo = f" - match image {garment_slots[i]} exactly (colour, fabric, pattern, details)" if garment_slots[i] else ""
        lines.append(f"- {p.slot}: {p.description}{colour}{photo}")
    if has_reference:
        lines += [
            "",
            "The last image is an earlier picture of this same person in this same outfit and scene. "
            "Keep the person, the clothes, the lighting and the location identical to it; only the camera angle changes.",
        ]
    lines += [
        "",
        f"Pose: {POSES[req.pose]}.",
        f"Setting: {SCENES[req.scene]}.",
        ANGLES[req.angle],
        "Whole body in frame from head to shoes, natural fit and drape, realistic fabric texture, "
        "professional fashion photography, no text, no logos added, no other people.",
    ]
    return "\n".join(lines)


class TryOnProvider(Protocol):
    model: str

    async def render(self, images: list[bytes], prompt: str, user_id: str) -> bytes: ...


class OpenAITryOn:
    def __init__(self, model: str = "gpt-image-2", quality: str = "medium", client: openai.AsyncOpenAI | None = None):
        self.model = model
        self.quality = quality
        self._client = client

    async def render(self, images: list[bytes], prompt: str, user_id: str) -> bytes:
        files = [(f"ref-{i}.jpg", b, "image/jpeg") for i, b in enumerate(images)]
        self._client = self._client or openai.AsyncOpenAI()
        try:
            res: Any = await self._client.images.edit(
                model=self.model,
                image=files,
                prompt=prompt,
                size="1024x1536",
                quality=self.quality,
                output_format="jpeg",
                output_compression=88,
                # A hash, never the account id itself.
                safety_identifier=hashlib.sha256(user_id.encode()).hexdigest()[:32],
            )
        except openai.BadRequestError as e:
            if "safety" in str(e).lower() or "moderation" in str(e).lower():
                raise GenerationError("The image service declined these photos.") from e
            raise GenerationError(f"Image request was rejected: {e}") from e
        except openai.APIError as e:
            raise GenerationError(f"Image request failed: {e}") from e
        data = res.data[0].b64_json if res.data else None
        if not data:
            raise GenerationError("The image service returned no picture.")
        return base64.b64decode(data)
