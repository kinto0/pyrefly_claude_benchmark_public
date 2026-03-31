from api.user_service import get_user

# Simple in-memory cache
_user_cache: dict[int, dict[str, str]] = {}


def warm_user_cache(user_id: int) -> None:
    """Pre-fetch a user and store a lightweight copy in the cache."""
    user = get_user(user_id)
    _user_cache[user_id] = {
        "username": user.username,
        "email": user.email,
    }


def get_cached_username(user_id: int) -> str:
    """Get username from cache, warming it first if needed."""
    if user_id not in _user_cache:
        warm_user_cache(user_id)
    return _user_cache[user_id]["username"]
