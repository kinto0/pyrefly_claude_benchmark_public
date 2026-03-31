from api.user_service import get_user


def get_billing_email(user_id: int) -> str:
    """Get the billing contact email for a user."""
    user = get_user(user_id)
    return user.email


def generate_invoice_header(user_id: int, amount: float) -> dict[str, str]:
    """Generate the header section of an invoice."""
    user = get_user(user_id)
    return {
        "bill_to": user.username,
        "email": user.email,
        "amount": f"${amount:.2f}",
        "account_status": "active" if user.is_active else "suspended",
    }
