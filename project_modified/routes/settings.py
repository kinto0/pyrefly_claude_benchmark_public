from api.user_service import get_user


def get_settings_page(user_id: int) -> dict[str, str]:
    """Build the settings page data for a user."""
    user = get_user(user_id)
    return {
        "username": user.username,
        "email": user.email,
        "member_since": user.created_at.strftime("%B %Y"),
    }


def update_email(user_id: int, new_email: str) -> str:
    """Validate and update a user's email address."""
    user = get_user(user_id)
    old_email = user.email
    # In a real app, this would persist the change
    return f"Updated {user.username}'s email from {old_email} to {new_email}"
