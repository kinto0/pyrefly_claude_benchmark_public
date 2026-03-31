from api.models import User
from api.user_service import get_user


def get_user_profile(user_id: int) -> dict[str, str]:
    """Build a profile response for the given user."""
    user: User = get_user(user_id)
    return {
        "username": user.username,
        "email": user.email,
        "member_since": user.created_at.isoformat(),
    }


def get_user_email(user_id: int) -> str:
    """Return just the email for a user."""
    user: User = get_user(user_id)
    return user.email
