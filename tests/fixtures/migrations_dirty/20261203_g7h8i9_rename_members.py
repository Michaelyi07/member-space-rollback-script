"""rename members table (violates add-only policy; use add-then-remove)

Revision ID: g7h8i9
Revises: d4e5f6
Create Date: 2026-12-03
"""
from alembic import op

revision = 'g7h8i9'
down_revision = 'd4e5f6'


def upgrade() -> None:
    op.rename_table('members', 'members_v2')


def downgrade() -> None:
    op.rename_table('members_v2', 'members')
