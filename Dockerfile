# Rakfilm API (server.py) untuk Google Cloud Run (K82).
# Build:  bash scripts/deploy_gcp.sh build   (= docker build --platform linux/amd64 -t rakfilm-api:local .)
# Jalan:  bash scripts/deploy_gcp.sh run     (= docker run --rm -p 8080:8080 --env-file .env rakfilm-api:local)
# Deploy: bash scripts/deploy_gcp.sh push && bash scripts/deploy_gcp.sh deploy   (lihat docs/deploy-gcp.md)

# Sistem operasi + Python dikunci: Debian slim, Python 3.12 (sama dengan .venv di Mac)
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PORT=8080

WORKDIR /srv

# Dependency dikunci: 75 paket (termasuk turunan) dengan versi pasti, sama dengan .venv yang teruji.
# Lapisan ini di-cache selama file kunci tidak berubah, jadi build ulang setelah ubah kode hanya beberapa detik.
COPY requirements-server.lock .
RUN pip install -r requirements-server.lock

# Hanya yang dibutuhkan server. Rahasia (.env) TIDAK pernah masuk image: diisi lewat --env-file / Secret Manager.
COPY app/ app/
COPY data/ data/
COPY server.py .

# Jangan jalan sebagai root
RUN useradd --create-home --uid 10001 rakfilm
USER rakfilm

EXPOSE 8080

# Cloud Run mengisi $PORT. Satu worker: penghitung kuota (app/quota.py) hidup di memori proses.
# Bentuk JSON + "sh -c" supaya $PORT terbaca; "exec" membuat uvicorn menerima SIGTERM langsung dari Cloud Run.
CMD ["sh", "-c", "exec uvicorn server:app --host 0.0.0.0 --port \"$PORT\" --workers 1 --timeout-graceful-shutdown 8"]
