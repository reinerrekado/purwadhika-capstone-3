# Rakfilm API (server.py) untuk Google Cloud Run (K82).
# Build lokal: docker build --platform linux/amd64 -t rakfilm-api .
# Jalankan:    docker run --rm -p 8080:8080 --env-file .env rakfilm-api
# Deploy GCP:  lihat docs/deploy-gcp.md (Cloud Build membangun image ini tanpa Docker di laptop)

FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PORT=8080

WORKDIR /srv

# Dependensi dulu: lapisan ini di-cache selama requirements-server.txt tidak berubah
COPY requirements-server.txt .
RUN pip install -r requirements-server.txt

# Hanya yang dibutuhkan server. Rahasia (.env) TIDAK pernah masuk image: diisi lewat env var / Secret Manager.
COPY app/ app/
COPY data/ data/
COPY server.py .

RUN useradd --create-home --uid 10001 rakfilm
USER rakfilm

EXPOSE 8080

# Cloud Run mengisi $PORT. Satu worker: penghitung kuota (app/quota.py) hidup di memori proses.
CMD exec uvicorn server:app --host 0.0.0.0 --port "$PORT" --workers 1 --timeout-graceful-shutdown 8
