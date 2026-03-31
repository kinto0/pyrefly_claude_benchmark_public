from api.user_service import get_user


def format_user_display(user_id: int) -> str:
    """Format a user's display name for UI rendering."""
    user = get_user(user_id)
    status = "active" if user.is_active else "inactive"
    return f"{user.username} ({status})"


def get_user_initials(user_id: int) -> str:
    """Get uppercase initials from a username."""
    user = get_user(user_id)
    return user.username[0].upper()
