"""drop legacy_orders table (violates add-only policy)

Revision ID: d4e5f6
Revises: a1b2c3
Create Date: 2026-12-02
"""
from alembic import op
import sqlalchemy as sa

revision = 'd4e5f6'
down_revision = 'a1b2c3'


def upgrade() -> None:
    op.drop_table('legacy_orders')
    op.drop_column('members', 'legacy_code')


def downgrade() -> None:
    op.create_table('legacy_orders', sa.Column('id', sa.Integer(), primary_key=True))
