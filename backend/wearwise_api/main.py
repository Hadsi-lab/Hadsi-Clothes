"""Wearwise API: AI features the app can't run on the device.

POST /v1/tag-item  photos of one item -> suggested tags
POST /v1/try-on    the user's photos + an outfit -> a picture of them wearing it
GET  /health       liveness check

Photos are processed in memory and never stored."""

from __future__ import annotations

import asyncio
import base64
import logging
from datetime import datetime, timezone
from typing import Optional

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware

from . import images
from .auth import DailyLimiter, NotSignedIn, TokenVerifier, User
from .providers import TaggingError, TaggingProvider, make_provider
from .schema import TagRequest, TagResponse, normalise
from .settings import Settings
from .tryon import OpenAITryOn, TryOnProvider, TryOnRequest, TryOnResponse, build_prompt

log = logging.getLogger("wearwise")


def create_app(
    settings: Optional[Settings] = None,
    provider: Optional[TaggingProvider] = None,
    verifier: Optional[TokenVerifier] = None,
    tryon: Optional[TryOnProvider] = None,
) -> FastAPI:
    settings = settings or Settings()
    app = FastAPI(title="Wearwise API", version="0.1.0", docs_url=None, redoc_url=None)
    app.state.settings = settings
    app.state.provider = provider or make_provider(settings)
    app.state.verifier = verifier or TokenVerifier(settings)
    app.state.limiter = DailyLimiter(settings.daily_tag_limit)
    app.state.tryon = tryon or OpenAITryOn(settings.tryon_model, settings.tryon_quality)
    app.state.tryon_limiter = DailyLimiter(settings.daily_tryon_limit)

    if settings.cors_origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=settings.cors_origins,
            allow_methods=["POST", "GET"],
            allow_headers=["Authorization", "Content-Type", "X-Wearwise-Provider"],
        )

    async def current_user(
        request: Request,
        authorization: Optional[str] = Header(default=None),
        x_wearwise_provider: Optional[str] = Header(default=None),
    ) -> User:
        try:
            return await request.app.state.verifier.verify(authorization, x_wearwise_provider)
        except NotSignedIn as e:
            raise HTTPException(status_code=401, detail=str(e)) from e

    @app.get("/health")
    async def health() -> dict[str, str]:
        return {"status": "ok"}

    @app.post("/v1/tag-item", response_model=TagResponse)
    async def tag_item(body: TagRequest, request: Request, user: User = Depends(current_user)) -> TagResponse:
        today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        if not request.app.state.limiter.take(user.id, today):
            raise HTTPException(status_code=429, detail="You've reached today's photo-tagging limit. Try again tomorrow.")
        try:
            photos = [images.prepare(p) for p in body.photos]
        except images.BadImage as e:
            raise HTTPException(status_code=400, detail=str(e)) from e

        tagger: TaggingProvider = request.app.state.provider
        try:
            raw = await asyncio.wait_for(tagger.tag(photos), timeout=90)
        except asyncio.TimeoutError as e:
            raise HTTPException(status_code=504, detail="Tagging took too long. Try again.") from e
        except TaggingError as e:
            log.warning("tagging failed: %s", e)
            raise HTTPException(status_code=502, detail="Couldn't tag these photos right now. Fill in the details yourself or try again.") from e
        return TagResponse(tags=normalise(raw), provider=tagger.name, model=tagger.model)

    @app.post("/v1/try-on", response_model=TryOnResponse)
    async def try_on(body: TryOnRequest, request: Request, user: User = Depends(current_user)) -> TryOnResponse:
        if not body.consent:
            raise HTTPException(status_code=400, detail="Agree to sending your photos before using Show on me.")
        if sum(1 for p in body.pieces if p.photo) > 4:
            raise HTTPException(status_code=400, detail="Use photos for at most 4 pieces.")
        today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        if not request.app.state.tryon_limiter.take(user.id, today):
            raise HTTPException(status_code=429, detail="You've made today's limit of pictures. Try again tomorrow.")
        try:
            refs = [images.prepare(p, 1024) for p in body.person_photos]
            n_person = len(refs)
            slots: list[int] = []
            for piece in body.pieces:
                if piece.photo:
                    refs.append(images.prepare(piece.photo, 768))
                    slots.append(len(refs))
                else:
                    slots.append(0)
            if body.reference:
                refs.append(images.prepare(body.reference, 1024))
        except images.BadImage as e:
            raise HTTPException(status_code=400, detail=str(e)) from e

        prompt = build_prompt(body, n_person, slots, body.reference is not None)
        renderer: TryOnProvider = request.app.state.tryon
        try:
            jpeg = await asyncio.wait_for(renderer.render(refs, prompt, user.id), timeout=170)
        except asyncio.TimeoutError as e:
            raise HTTPException(status_code=504, detail="The picture took too long. Try again.") from e
        except TaggingError as e:
            log.warning("try-on failed: %s", e)
            msg = str(e) if "declined" in str(e) else "Couldn't make the picture right now. Try again."
            raise HTTPException(status_code=502, detail=msg) from e
        return TryOnResponse(image=base64.b64encode(jpeg).decode("ascii"), model=renderer.model)

    return app


# Run with: uvicorn --factory wearwise_api.main:create_app
