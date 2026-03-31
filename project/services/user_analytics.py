from datetime import datetime

from api.user_service import get_user


def track_login(user_id: int) -> dict[str, object]:
    """Record a login event for analytics."""
    user = get_user(user_id)
    return {
        "event": "login",
        "user_id": user.id,
        "username": user.username,
        "is_active": user.is_active,
        "timestamp": datetime.now().isoformat(),
    }


def get_user_activity_summary(user_id: int) -> dict[str, object]:
    """Build an activity summary for the analytics dashboard."""
    user = get_user(user_id)
    days_since_join = (datetime.now() - user.created_at).days
    return {
        "username": user.username,
        "email": user.email,
        "days_active": days_since_join,
        "status": "active" if user.is_active else "churned",
    }
