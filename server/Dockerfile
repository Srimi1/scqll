FROM python:3.12-slim
COPY --from=ghcr.io/astral-sh/uv:0.11.6 /uv /usr/local/bin/
RUN apt-get update \
    && apt-get install --no-install-recommends -y ffmpeg \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /srv
COPY pyproject.toml uv.lock ./
ARG AI=false
RUN if [ "$AI" = true ]; then uv sync --locked --no-dev --extra ai; else uv sync --locked --no-dev; fi
ENV PATH="/srv/.venv/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
COPY api.py worker.py ./
USER 10001
CMD ["uvicorn","api:app","--host","0.0.0.0","--port","8000","--no-access-log"]
