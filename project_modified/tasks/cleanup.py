from datetime import datetime

from api.user_service import get_user


def is_eligible_for_cleanup(user_id: int, inactive_days: int = 365) -> bool:
    """Check if an inactive user's account is eligible for cleanup."""
    user = get_user(user_id)
    if user.is_active:
        return False
    age = (datetime.now() - user.created_at).days
    return age > inactive_days


def get_cleanup_summary(user_id: int) -> str:
    """Generate a summary line for the cleanup report."""
    user = get_user(user_id)
    status = "ACTIVE" if user.is_active else "INACTIVE"
    return f"[{status}] {user.username} ({user.email}) - joined {user.created_at.date()}"
