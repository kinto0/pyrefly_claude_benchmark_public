from api.user_service import get_user


def test_get_user_returns_correct_username() -> None:
    user = get_user(1)
    assert user.username == "alice"


def test_get_user_email() -> None:
    user = get_user(2)
    assert user.email == "bob@example.com"


def test_get_user_is_active_by_default() -> None:
    user = get_user(1)
    assert user.is_active is True


def test_get_inactive_user() -> None:
    user = get_user(3)
    assert user.is_active is False
