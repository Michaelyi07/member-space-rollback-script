"""add member_tags table (add-only fixture)

Revision ID: a1b2c3
Revises: 9z8y7x
Create Date: 2026-12-01
"""
from alembic import op
import sqlalchemy as sa

revision = 'a1b2c3'
down_revision = '9z8y7x'


def upgrade() -> None:
    op.create_table(
        'member_tags',
        sa.Column('id', sa.UUID(), primary_key=True),
        sa.Column('org_id', sa.UUID(), nullable=False),
        sa.Column('name', sa.String(64), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now()),
    )
    op.create_index('ix_member_tags_org', 'member_tags', ['org_id'])
    op.add_column('members', sa.Column('tags_note', sa.String(255), nullable=True))


def downgrade() -> None:
    op.drop_table('member_tags')
