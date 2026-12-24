"""Slows down password guessing.

Kept in memory: V1 runs one instance, and a restart only forgets recent failures. Counted
per email whether or not an account exists, so the answer reveals nothing. People already
signed in are not affected.
"""

import time
from collections import OrderedDict
from collections.abc import Callable

from app.common.errors import ApiError

MAX_FAILURES = 10
WINDOW_SECONDS = 15 * 60
MAX_EMAILS = 10_000


class LoginAttempts:
    def __init__(self, clock: Callable[[], float] = time.monotonic) -> None:
        self._clock = clock
        self._failures: OrderedDict[str, list[float]] = OrderedDict()

    def _recent(self, email: str) -> list[float]:
        since = self._clock() - WINDOW_SECONDS
        return [at for at in self._failures.get(email, ()) if at > since]

    def check(self, email: str) -> None:
        """Refuses before the costly password check once there were too many failures."""
        if len(self._recent(email)) >= MAX_FAILURES:
            raise ApiError(
                429,
                "TOO_MANY_ATTEMPTS",
                "Too many attempts. Try again in 15 minutes.",
            )

    def failed(self, email: str) -> None:
        self._failures[email] = [*self._recent(email), self._clock()]
        self._failures.move_to_end(email)
        while len(self._failures) > MAX_EMAILS:
            self._failures.popitem(last=False)

    def succeeded(self, email: str) -> None:
        self._failures.pop(email, None)


login_attempts = LoginAttempts()
