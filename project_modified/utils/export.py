import json

from api.user_service import get_user


def export_user_json(user_id: int) -> str:
    """Export a user's data as a JSON string for GDPR compliance."""
    user = get_user(user_id)
    data = {
        "id": user.id,
        "username": user.username,
        "email": user.email,
        "created_at": user.created_at.isoformat(),
        "is_active": user.is_active,
    }
    return json.dumps(data, indent=2)


def export_users_csv_row(user_id: int) -> str:
    """Generate a CSV row for a user."""
    user = get_user(user_id)
    return f"{user.id},{user.username},{user.email},{user.is_active}"
