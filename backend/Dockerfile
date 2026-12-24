FROM ghcr.io/astral-sh/uv:python3.13-bookworm-slim

ENV PYTHONUNBUFFERED=1 \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    PATH="/app/.venv/bin:$PATH"

WORKDIR /app

# Install pinned production dependencies before copying application files.
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project

COPY app ./app
COPY migrations ./migrations
COPY alembic.ini ./alembic.ini

# Compile once here, not on every start of a small server.
RUN python -m compileall -q app migrations

# The public API never needs root privileges.
RUN useradd --system --uid 10001 --create-home familymed \
    && chown -R familymed:familymed /app
USER familymed

EXPOSE 10000

# Migrates, loads the medicine list, then serves; see app/serve.py.
CMD ["python", "-m", "app.serve"]
