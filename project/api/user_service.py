from datetime import datetime

from api.models import User

# Simulated database
_USERS: dict[int, User] = {
    1: User(id=1, username="alice", email="alice@example.com", created_at=datetime(2024, 1, 15)),
    2: User(id=2, username="bob", email="bob@example.com", created_at=datetime(2024, 3, 22)),
    3: User(id=3, username="charlie", email="charlie@example.com", created_at=datetime(2024, 6, 1), is_active=False),
}


def get_user(user_id: int) -> User:
    """Fetch a user by ID. Raises KeyError if not found."""
    return _USERS[user_id]
