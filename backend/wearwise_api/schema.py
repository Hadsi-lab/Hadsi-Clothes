"""Tag vocabulary shared with the app, the JSON schema sent to the model, and
clean-up of what comes back. Keep the lists in step with
app/lib/models/catalog.dart."""

from __future__ import annotations

from typing import Any, Literal, Optional

from pydantic import BaseModel, Field

CATEGORIES = [
    "top", "bottom", "onePiece", "outerwear", "shoes", "bag", "accessory", "swimwear", "sleepwear",
]
COLOURS = [
    "black", "white", "grey", "navy", "cream", "beige", "tan", "brown", "denim", "olive", "green",
    "blue", "light blue", "red", "burgundy", "pink", "purple", "yellow", "orange", "gold", "silver",
]
PATTERNS = ["plain", "striped", "checked", "floral", "printed", "textured"]
SEASONS = ["summer", "autumn", "winter", "spring"]
CONFIDENCE = ["low", "medium", "high"]


def _nullable_string(description: str) -> dict[str, Any]:
    return {"anyOf": [{"type": "string"}, {"type": "null"}], "description": description}


# Strict JSON schema for the model's answer. Both OpenAI and Claude structured
# outputs accept this subset: objects with additionalProperties false, every
# property required, enums, arrays and anyOf-with-null.
TAGS_SCHEMA: dict[str, Any] = {
    "type": "object",
    "additionalProperties": False,
    "required": [
        "is_clothing", "name", "category", "colours", "pattern", "formality", "warmth",
        "waterproof", "activewear", "seasons", "brand", "size", "material", "confidence",
    ],
    "properties": {
        "is_clothing": {
            "type": "boolean",
            "description": "False if the photos don't show a clothing item, shoes, bag or accessory.",
        },
        "name": {
            "type": "string",
            "description": "Short everyday name, colour first, 2-5 words, e.g. 'Navy linen shirt'.",
        },
        "category": {"type": "string", "enum": CATEGORIES},
        "colours": {
            "type": "array",
            "items": {"type": "string", "enum": COLOURS},
            "description": "1-4 colours from the list, main colour first.",
        },
        "pattern": {"type": "string", "enum": PATTERNS},
        "formality": {
            "type": "integer",
            "enum": [1, 2, 3, 4, 5],
            "description": "1 very casual (gym, lounge), 2 casual, 3 smart casual, 4 smart (office, dinner), 5 formal (suit, gown).",
        },
        "warmth": {
            "type": "integer",
            "enum": [1, 2, 3, 4, 5],
            "description": "1 for hot days (singlet, shorts, sandals), 3 mild, 5 for cold weather (wool coat, boots).",
        },
        "waterproof": {"type": "boolean"},
        "activewear": {"type": "boolean", "description": "Made for sport, running or the gym."},
        "seasons": {
            "type": "array",
            "items": {"type": "string", "enum": SEASONS},
            "description": "Seasons it suits. Empty if it suits all year.",
        },
        "brand": _nullable_string("Brand, only if readable on a label or logo. Otherwise null."),
        "size": _nullable_string("Size, only if readable on a label (e.g. 'M', '10', 'EU 42'). Otherwise null."),
        "material": _nullable_string("Fabric, only if readable on a care label (e.g. '100% linen'). Otherwise null."),
        "confidence": {"type": "string", "enum": CONFIDENCE},
    },
}


class TagRequest(BaseModel):
    """Photos of one item, base64-encoded (JPEG, PNG or WebP)."""

    photos: list[str] = Field(min_length=1, max_length=5)


class ItemTags(BaseModel):
    is_clothing: bool
    name: str
    category: Literal["top", "bottom", "onePiece", "outerwear", "shoes", "bag", "accessory", "swimwear", "sleepwear"]
    colours: list[str]
    pattern: str
    formality: int
    warmth: int
    waterproof: bool
    activewear: bool
    seasons: list[str]
    brand: Optional[str]
    size: Optional[str]
    material: Optional[str]
    confidence: str


class TagResponse(BaseModel):
    tags: ItemTags
    provider: str
    model: str


def _clamp(v: Any, default: int) -> int:
    try:
        return max(1, min(5, int(v)))
    except (TypeError, ValueError):
        return default


def _clean_text(v: Any, limit: int) -> Optional[str]:
    if not isinstance(v, str):
        return None
    v = " ".join(v.split())[:limit]
    return v or None


def normalise(raw: dict[str, Any]) -> ItemTags:
    """Coerce a model answer into the app's vocabulary, whatever the provider returned."""
    colours: list[str] = []
    for c in raw.get("colours") or []:
        c = str(c).lower().strip()
        if c in COLOURS and c not in colours:
            colours.append(c)
    seasons = [s for s in dict.fromkeys(str(s).lower() for s in raw.get("seasons") or []) if s in SEASONS]
    if len(seasons) == len(SEASONS):
        seasons = []  # all year
    category = raw.get("category")
    pattern = str(raw.get("pattern") or "plain").lower()
    confidence = str(raw.get("confidence") or "medium").lower()
    return ItemTags(
        is_clothing=bool(raw.get("is_clothing", True)),
        name=_clean_text(raw.get("name"), 60) or "New item",
        category=category if category in CATEGORIES else "top",
        colours=colours[:4],
        pattern=pattern if pattern in PATTERNS else "plain",
        formality=_clamp(raw.get("formality"), 3),
        warmth=_clamp(raw.get("warmth"), 2),
        waterproof=bool(raw.get("waterproof", False)),
        activewear=bool(raw.get("activewear", False)),
        seasons=seasons,
        brand=_clean_text(raw.get("brand"), 40),
        size=_clean_text(raw.get("size"), 20),
        material=_clean_text(raw.get("material"), 80),
        confidence=confidence if confidence in CONFIDENCE else "medium",
    )
