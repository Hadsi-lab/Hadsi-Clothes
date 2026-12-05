"""Checks that a request comes from someone signed in to Wearwise.

The app sends the access token it already holds for the user's Google Drive
or OneDrive. We confirm it with Google or Microsoft and use their account ID
as the user ID. Nothing is stored except a short in-memory cache."""

from __future__ import annotations

import hashlib
import time
from dataclasses import dataclass
from typing import Optional

import httpx

from .settings import Settings


@dataclass(frozen=True)
class User:
    id: str
    provider: str


class NotSignedIn(Exception):
    pass


class TokenVerifier:
    CACHE_SECONDS = 600

    def __init__(self, settings: Settings, client: Optional[httpx.AsyncClient] = None):
        self._settings = settings
        self._http = client or httpx.AsyncClient(timeout=10)
        self._cache: dict[str, tuple[User, float]] = {}

    async def verify(self, authorization: Optional[str], provider: Optional[str]) -> User:
        if not authorization or not authorization.lower().startswith("bearer "):
            if self._settings.allow_anonymous:
                return User(id="anonymous", provider="dev")
            raise NotSignedIn("Sign in with Google or Microsoft to use photo tagging.")
        token = authorization[7:].strip()
        key = hashlib.sha256(f"{provider}:{token}".encode()).hexdigest()
        cached = self._cache.get(key)
        now = time.monotonic()
        if cached and cached[1] > now:
            return cached[0]

        if provider == "google":
            user, ttl = await self._google(token)
        elif provider == "microsoft":
            user, ttl = await self._microsoft(token)
        else:
            raise NotSignedIn("Unknown sign-in provider.")

        if len(self._cache) > 10_000:
            self._cache.clear()
        self._cache[key] = (user, now + min(ttl, self.CACHE_SECONDS))
        return user

    async def _google(self, token: str) -> tuple[User, float]:
        res = await self._http.get("https://oauth2.googleapis.com/tokeninfo", params={"access_token": token})
        if res.status_code != 200:
            raise NotSignedIn("Your Google sign-in has expired. Reconnect and try again.")
        info = res.json()
        allowed = self._settings.google_client_ids
        if allowed and info.get("azp") not in allowed and info.get("aud") not in allowed:
            raise NotSignedIn("This Google sign-in wasn't issued to Wearwise.")
        sub = info.get("sub")
        if not sub:
            raise NotSignedIn("Google didn't confirm the account.")
        return User(id=f"google:{sub}", provider="google"), float(info.get("expires_in", 300))

    async def _microsoft(self, token: str) -> tuple[User, float]:
        res = await self._http.get(
            "https://graph.microsoft.com/v1.0/me",
            params={"$select": "id"},
            headers={"Authorization": f"Bearer {token}"},
        )
        if res.status_code != 200:
            raise NotSignedIn("Your Microsoft sign-in has expired. Reconnect and try again.")
        uid = res.json().get("id")
        if not uid:
            raise NotSignedIn("Microsoft didn't confirm the account.")
        return User(id=f"microsoft:{uid}", provider="microsoft"), 300.0


class DailyLimiter:
    """Per-user daily request counter (in memory; one server instance)."""

    def __init__(self, limit: int):
        self.limit = limit
        self._day = ""
        self._counts: dict[str, int] = {}

    def take(self, user_id: str, today: str) -> bool:
        if today != self._day:
            self._day, self._counts = today, {}
        used = self._counts.get(user_id, 0)
        if used >= self.limit:
            return False
        self._counts[user_id] = used + 1
        return True
