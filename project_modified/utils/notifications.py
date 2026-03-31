from api.user_service import get_user


def notify_user(user_id: int, message: str) -> dict[str, str]:
    """Send a notification to a user."""
    user = get_user(user_id)
    return {
        "to": user.email,
        "subject": f"Notification for {user.username}",
        "body": message,
    }
