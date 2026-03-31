from api.user_service import get_user


def user_dashboard(user_id: int) -> dict[str, object]:
    """Render dashboard data for a user."""
    user = get_user(user_id)
    return {
        "welcome": f"Hello, {user.username}!",
        "active": user.is_active,
        "email": user.email,
    }
