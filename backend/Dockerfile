FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY . .
RUN pip install --no-cache-dir .

EXPOSE 8000

# The API starts only after PostgreSQL is healthy; schema migrations are not yet shipped.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
