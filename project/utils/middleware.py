from api.user_service import get_user


def check_user_active(user_id: int) -> bool:
    """Middleware check: is the user active?"""
    user = get_user(user_id)
    return user.is_active


def get_user_for_audit(user_id: int) -> dict[str, str]:
    """Build an audit log entry for a user action."""
    user = get_user(user_id)
    return {
        "user_id": str(user.id),
        "username": user.username,
        "email": user.email,
    }
