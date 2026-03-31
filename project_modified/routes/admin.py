from api.user_service import get_user


def get_admin_user_detail(user_id: int) -> dict[str, object]:
    """Fetch detailed user info for the admin panel."""
    user = get_user(user_id)
    return {
        "id": user.id,
        "username": user.username,
        "email": user.email,
        "is_active": user.is_active,
        "created_at": user.created_at.isoformat(),
        "can_delete": not user.is_active,
    }


def toggle_user_status(user_id: int) -> str:
    """Toggle a user's active status and return the new state."""
    user = get_user(user_id)
    new_status = not user.is_active
    # In a real app, this would persist the change
    return f"{user.username} is now {'active' if new_status else 'inactive'}"
