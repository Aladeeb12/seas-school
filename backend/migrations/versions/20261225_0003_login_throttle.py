"""Add persistent login attempt throttling.

Revision ID: 20261225_0003
Revises: 20261225_0002
"""

import sqlalchemy as sa
from alembic import op

revision = "20261225_0003"
down_revision = "20261225_0002"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "auth_login_attempts",
        sa.Column("key_hash", sa.String(length=64), nullable=False),
        sa.Column("failed_attempts", sa.Integer(), server_default="0", nullable=False),
        sa.Column("window_started_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("locked_until", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("CURRENT_TIMESTAMP"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("key_hash", name="pk_auth_login_attempts"),
    )


def downgrade() -> None:
    op.drop_table("auth_login_attempts")
