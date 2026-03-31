from datetime import datetime

from api.models import User

# Simulated database
_USERS: dict[int, User] = {
    1: User(id=1, username="alice", email="alice@example.com", created_at=datetime(2024, 1, 15)),
    2: User(id=2, username="bob", email="bob@example.com", created_at=datetime(2024, 3, 22)),
    3: User(id=3, username="charlie", email="charlie@example.com", created_at=datetime(2024, 6, 1), is_active=False),
}


def get_user(user_id: int, include_deleted: bool = False) -> User | None:
    """Fetch a user by ID. Returns None if not found or if user is inactive
    and include_deleted is False."""
    user = _USERS.get(user_id)
    if user is None:
        return None
    if not user.is_active and not include_deleted:
        return None
    return user
