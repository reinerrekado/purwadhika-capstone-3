#!/usr/bin/env bash
# Rakfilm API: build dan uji image Docker di Mac, lalu deploy ke Google Cloud Run (K82).
# Panduan lengkap: docs/deploy-gcp.md
#
# Pemakaian: bash scripts/deploy_gcp.sh <langkah>
#
#   Di Mac (cukup Docker):
#     lock      buat ulang requirements-server.lock (semua paket, versi pasti) dari requirements-server.txt
#     build     docker build image untuk linux/amd64 (platform Cloud Run)
#     run       jalankan container di http://localhost:8080 memakai .env
#     test      uji /health, /docs, dan satu pertanyaan (±Rp30). Tanpa argumen: localhost; "cloud": Cloud Run
#
#   Ke GCP (perlu gcloud; project dari `gcloud config set project <ID>`):
#     setup     sekali: aktifkan API, buat repository Artifact Registry, izinkan Docker push, izin baca secret
#     secrets   salin 5 rahasia dari .env ke Secret Manager (+ API_KEY acak kalau belum ada)
#     push      beri tag image lokal lalu docker push ke Artifact Registry
#     deploy    gcloud run deploy memakai image yang sudah di-push
#     all       build + push + deploy + test cloud
#     url       cetak Service URL
#     logs      50 baris log terakhir
#
# Pengaturan bisa ditimpa lewat env, misalnya: REGION=asia-southeast2 bash scripts/deploy_gcp.sh deploy

set -euo pipefail
cd "$(dirname "$0")/.."

REGION="${REGION:-europe-west2}"        # dekat Qdrant (eu-west-2) dan Langfuse EU
SERVICE="${SERVICE:-rakfilm-api}"
REPO="${REPO:-rakfilm}"                 # nama repository di Artifact Registry
LOCAL_IMAGE="$SERVICE:local"
SECRETS=(OPENROUTER_API_KEY QDRANT_URL QDRANT_API_KEY LANGFUSE_PUBLIC_KEY LANGFUSE_SECRET_KEY)
ENV_VARS="LLM_MODEL=openai/gpt-4.1-mini,EMBEDDING_MODEL=openai/text-embedding-3-small,RERANK_MODEL=qwen/qwen3-reranker-8b,QDRANT_COLLECTION=imdb_movies,LANGFUSE_HOST=https://cloud.langfuse.com"

say() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die() { printf '\033[31mGagal: %s\033[0m\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null || die "$1 belum terpasang. $2"; }

project() {
  need gcloud "Lihat docs/deploy-gcp.md bagian 3."
  local id="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}"
  [[ -n "$id" ]] || die "project GCP belum dipilih: gcloud config set project <PROJECT_ID>"
  echo "$id"
}
image() { echo "$REGION-docker.pkg.dev/$(project)/$REPO/$SERVICE:${TAG:-$(git rev-parse --short HEAD)}"; }

cmd_lock() {
  need uv "uv dipakai untuk membuat venv proyek (lihat LANJUT-DI-MAC.md)."
  say "Kunci semua dependency untuk Linux x86_64 + Python 3.12, versi disamakan dengan .venv yang teruji"
  local freeze body
  freeze="$(mktemp)"; body="$(mktemp)"
  uv pip freeze --python .venv/bin/python > "$freeze"
  uv pip compile requirements-server.txt --constraint "$freeze" --python-platform x86_64-unknown-linux-gnu \
    --python-version 3.12 -q --no-header --annotation-style line -o "$body"
  {
    echo "# File kunci dependency server.py: SEMUA paket (termasuk turunan) dengan versi pasti, untuk Docker / Cloud Run (K82)."
    echo "# Versi disamakan dengan .venv yang sudah teruji (eval 17/17). Jangan diedit manual; buat ulang dengan:"
    echo "#   bash scripts/deploy_gcp.sh lock"
    echo
    sed -E -e 's/, -c [^ ,]+//' -e 's/-c [^ ,]+, //' "$body"  # buang path file sementara dari anotasi "via"
  } > requirements-server.lock
  rm -f "$freeze" "$body"
  echo "requirements-server.lock: $(grep -c '==' requirements-server.lock) paket"
}

cmd_build() {
  need docker "Pasang Docker Desktop (docs/deploy-gcp.md bagian 1)."
  say "docker build $LOCAL_IMAGE (linux/amd64)"
  docker build --platform linux/amd64 -t "$LOCAL_IMAGE" .
  docker image ls "$LOCAL_IMAGE"
}

cmd_run() {
  need docker "Pasang Docker Desktop (docs/deploy-gcp.md bagian 1)."
  [[ -f .env ]] || die ".env tidak ada di akar repo."
  say "Container jalan di http://localhost:8080 (dokumentasi: /docs). Hentikan dengan Ctrl+C."
  docker run --rm --platform linux/amd64 -p 8080:8080 --env-file .env --name "$SERVICE" "$LOCAL_IMAGE"
}

cmd_test() {
  local url="http://localhost:8080" key="${API_KEY:-}"
  if [[ "${1:-}" == "cloud" ]]; then
    url="$(cmd_url)"
    key="$(gcloud secrets versions access latest --secret API_KEY)"
  fi
  say "Uji $url"
  curl -fsS "$url/health" && echo "   <- /health"
  curl -fsS -o /dev/null -w "%{http_code}   <- /docs\n" "$url/docs"
  say "Satu pertanyaan sungguhan (±Rp30, tercatat di Langfuse)"
  curl -fsS -X POST "$url/chat" -H "X-API-Key: $key" -H 'content-type: application/json' \
    -d '{"messages":[{"role":"user","content":"Siapa sutradara Parasite?"}]}' \
    | python3 -c 'import json,sys; r=json.load(sys.stdin); print("jawaban :", r["answer"]); print("rute    :", " -> ".join(["supervisor", *r["route"]])); print("tool    :", ", ".join(c["name"] for c in r["tool_calls"])); print("trace_id:", r["trace_id"])'
}

cmd_setup() {
  local id number sa
  id="$(project)"
  say "Aktifkan API di project $id"
  gcloud services enable run.googleapis.com artifactregistry.googleapis.com secretmanager.googleapis.com
  say "Repository Docker '$REPO' di $REGION"
  gcloud artifacts repositories describe "$REPO" --location "$REGION" >/dev/null 2>&1 \
    || gcloud artifacts repositories create "$REPO" --repository-format=docker --location="$REGION" \
         --description="Image Rakfilm API"
  say "Izinkan docker push ke $REGION-docker.pkg.dev"
  gcloud auth configure-docker "$REGION-docker.pkg.dev" --quiet
  say "Izinkan Cloud Run membaca Secret Manager"
  number="$(gcloud projects describe "$id" --format='value(projectNumber)')"
  sa="serviceAccount:${number}-compute@developer.gserviceaccount.com"
  gcloud projects add-iam-policy-binding "$id" --member="$sa" --role="roles/secretmanager.secretAccessor" \
    --condition=None --quiet >/dev/null
  echo "Selesai. Berikutnya: bash scripts/deploy_gcp.sh secrets"
}

put_secret() {  # put_secret NAMA  (nilai dibaca dari stdin; versi baru kalau secret sudah ada)
  if gcloud secrets describe "$1" >/dev/null 2>&1; then
    gcloud secrets versions add "$1" --data-file=- >/dev/null
  else
    gcloud secrets create "$1" --data-file=- >/dev/null
  fi
  echo "   $1 tersimpan"
}

cmd_secrets() {
  project >/dev/null
  [[ -f .env ]] || die ".env tidak ada di akar repo."
  say "Salin rahasia dari .env ke Secret Manager (nilainya tidak ditampilkan)"
  local name value
  for name in "${SECRETS[@]}"; do
    value="$(grep -E "^$name=" .env | head -1 | cut -d= -f2- | tr -d '\r\n')"
    [[ -n "$value" ]] || die "$name kosong di .env"
    printf '%s' "$value" | put_secret "$name"
  done
  if gcloud secrets describe API_KEY >/dev/null 2>&1; then
    echo "   API_KEY sudah ada, tidak diganti"
  else
    openssl rand -hex 24 | tr -d '\n' | put_secret API_KEY
  fi
}

cmd_push() {
  need docker "Pasang Docker Desktop (docs/deploy-gcp.md bagian 1)."
  local target
  target="$(image)"
  say "docker push $target"
  docker tag "$LOCAL_IMAGE" "$target"
  docker push "$target"
}

cmd_deploy() {
  local target secrets name
  target="$(image)"
  secrets="API_KEY=API_KEY:latest"
  for name in "${SECRETS[@]}"; do secrets+=",$name=$name:latest"; done
  say "gcloud run deploy $SERVICE <- $target"
  gcloud run deploy "$SERVICE" \
    --image "$target" \
    --region "$REGION" \
    --allow-unauthenticated \
    --memory 1Gi --cpu 1 \
    --min-instances 0 --max-instances 1 \
    --timeout 120 \
    --set-env-vars "$ENV_VARS" \
    --set-secrets "$secrets"
}

cmd_url() { gcloud run services describe "$SERVICE" --region "$REGION" --format='value(status.url)'; }
cmd_logs() { gcloud run services logs read "$SERVICE" --region "$REGION" --limit 50; }
cmd_all() { cmd_build; cmd_push; cmd_deploy; cmd_test cloud; }

case "${1:-}" in
  lock|build|run|test|setup|secrets|push|deploy|all|url|logs) step="$1"; shift; "cmd_$step" "$@" ;;
  *) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
