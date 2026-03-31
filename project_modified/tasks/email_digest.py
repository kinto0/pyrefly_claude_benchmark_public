from api.user_service import get_user


def build_digest_for_user(user_id: int) -> dict[str, str]:
    """Build a weekly email digest payload for a user."""
    user = get_user(user_id)
    return {
        "to": user.email,
        "subject": f"Weekly digest for {user.username}",
        "greeting": f"Hi {user.username},",
        "footer": f"You've been a member since {user.created_at.strftime('%B %Y')}.",
    }


def should_send_digest(user_id: int) -> bool:
    """Check whether a user should receive the digest email."""
    user = get_user(user_id)
    return user.is_active
