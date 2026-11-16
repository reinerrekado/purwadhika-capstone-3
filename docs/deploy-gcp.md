# Deploy Rakfilm API ke Google Cloud Run

`server.py` (FastAPI) membungkus agent yang sama dengan app Streamlit: supervisor + `rag_agent` + `data_agent`. `Dockerfile` membangun image-nya. Panduan ini memakai **Cloud Build** (`gcloud run deploy --source .`), jadi **Docker tidak perlu terpasang di laptop**: kode diunggah, image dibangun di GCP, lalu dijalankan di Cloud Run. Alasan dan pilihan desainnya ada di K82 (`notes/keputusan-desain.md`).

## 0. Isi paket

| File | Fungsi |
|---|---|
| `server.py` | API: `GET /health`, `POST /chat`, `POST /chat/stream` (SSE), `POST /feedback`, dokumentasi di `/docs` |
| `requirements-server.txt` | dependensi server saja (tanpa streamlit dan pillow, jadi image lebih kecil) |
| `Dockerfile` | `python:3.12-slim`, user non-root, port dari `$PORT` |
| `.dockerignore` | whitelist: hanya `app/`, `data/`, `server.py`, `requirements-server.txt` yang masuk build |
| `.gcloudignore` | yang tidak diunggah ke Cloud Build (`.env`, `.git`, `video-latihan/`, dll.) |

Rahasia **tidak pernah** masuk image. Di Cloud Run, nilainya diambil dari Secret Manager.

## 1. Coba lokal dulu

```bash
source .venv/bin/activate
pip install fastapi==0.163.1 uvicorn==0.54.0      # sekali saja
uvicorn server:app --reload --port 8080            # .env dibaca otomatis oleh app/config.py
```

Buka <http://localhost:8080/docs>, lalu coba `POST /chat`:

```bash
curl -s -X POST localhost:8080/chat -H 'content-type: application/json' \
  -d '{"messages":[{"role":"user","content":"Film sci-fi tentang mimpi di dalam mimpi?"}]}'
```

Kalau Docker terpasang: `docker build --platform linux/amd64 -t rakfilm-api . && docker run --rm -p 8080:8080 --env-file .env rakfilm-api`.

## 2. Siapkan gcloud (sekali)

1. Pasang Google Cloud CLI tanpa Homebrew: unduh arsip macOS (ARM untuk Apple Silicon) dari <https://cloud.google.com/sdk/docs/install>, ekstrak ke folder rumah, jalankan `./google-cloud-sdk/install.sh`, lalu buka terminal baru.
2. Masuk dan pilih project (buat dulu di console.cloud.google.com, billing harus aktif):

```bash
gcloud auth login
gcloud config set project <PROJECT_ID>
gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com secretmanager.googleapis.com
```

## 3. Simpan rahasia di Secret Manager (sekali)

Nilainya dibaca dari `.env` lokal, jadi tidak perlu diketik ulang. Nama secret = nama variabel.

```bash
for NAME in OPENROUTER_API_KEY QDRANT_URL QDRANT_API_KEY LANGFUSE_PUBLIC_KEY LANGFUSE_SECRET_KEY; do
  grep "^$NAME=" .env | cut -d= -f2- | tr -d '\n' | gcloud secrets create "$NAME" --data-file=-
done
openssl rand -hex 24 | tr -d '\n' | gcloud secrets create API_KEY --data-file=-   # kunci untuk pemakai API
```

Izinkan Cloud Run membaca secret (service account bawaan Compute Engine):

```bash
PROJECT_NUMBER=$(gcloud projects describe $(gcloud config get-value project) --format='value(projectNumber)')
gcloud projects add-iam-policy-binding $(gcloud config get-value project) \
  --member="serviceAccount:${PROJECT_NUMBER}-compute@developer.gserviceaccount.com" \
  --role="roles/secretmanager.secretAccessor"
```

`QDRANT_URL` ikut disimpan sebagai secret karena alamat cluster sengaja tidak ditulis di repo publik.

## 4. Deploy

Dari akar repo:

```bash
gcloud run deploy rakfilm-api \
  --source . \
  --region europe-west2 \
  --allow-unauthenticated \
  --memory 1Gi --cpu 1 \
  --min-instances 0 --max-instances 1 \
  --timeout 120 \
  --set-env-vars "LLM_MODEL=openai/gpt-4.1-mini,EMBEDDING_MODEL=openai/text-embedding-3-small,RERANK_MODEL=qwen/qwen3-reranker-8b,QDRANT_COLLECTION=imdb_movies,LANGFUSE_HOST=https://cloud.langfuse.com" \
  --set-secrets "OPENROUTER_API_KEY=OPENROUTER_API_KEY:latest,QDRANT_URL=QDRANT_URL:latest,QDRANT_API_KEY=QDRANT_API_KEY:latest,LANGFUSE_PUBLIC_KEY=LANGFUSE_PUBLIC_KEY:latest,LANGFUSE_SECRET_KEY=LANGFUSE_SECRET_KEY:latest,API_KEY=API_KEY:latest"
```

Kalau ditanya membuat repository Artifact Registry, jawab `Y`. Build pertama ±3–5 menit. Di akhir, gcloud mencetak **Service URL**.

Kenapa angka-angka ini:

| Opsi | Alasan |
|---|---|
| `europe-west2` (London) | Qdrant ada di `eu-west-2` (London) dan Langfuse di EU. Satu pertanyaan memicu beberapa panggilan ke keduanya, jadi server dekat backend lebih cepat daripada server dekat pengguna. |
| `--max-instances 1` | Penghitung kuota (`app/quota.py`, K68: 30/sesi, 150/jam) hidup di memori proses. Satu instance = batasnya berlaku global, dan biaya OpenRouter tetap terkendali. |
| `--min-instances 0` | Tidak ada biaya saat sepi. Harganya *cold start* ±5–10 detik di pertanyaan pertama. |
| `--memory 1Gi` | pandas + LangChain + dua CSV. 512 MiB terlalu mepet. |
| `--timeout 120` | Satu jawaban ±10–20 detik; batas ini memberi ruang kalau OpenRouter lambat. |
| `--allow-unauthenticated` | Cloud Run tidak meminta login Google; yang menjaga API adalah header `X-API-Key` (secret `API_KEY`). `/health` dan `/docs` tetap terbuka. |

## 5. Uji hasil deploy

```bash
URL=$(gcloud run services describe rakfilm-api --region europe-west2 --format='value(status.url)')
KEY=$(gcloud secrets versions access latest --secret API_KEY)

curl -s $URL/health
curl -s -X POST $URL/chat -H "X-API-Key: $KEY" -H 'content-type: application/json' \
  -d '{"messages":[{"role":"user","content":"Siapa sutradara Parasite?"}]}'
curl -sN -X POST $URL/chat/stream -H "X-API-Key: $KEY" -H 'content-type: application/json' \
  -d '{"messages":[{"role":"user","content":"Top 3 film Nolan"}]}'
```

Trace-nya muncul di Langfuse seperti dari app Streamlit (session = `session_id` dari respons).

## 6. Memakai API

- **Percakapan lanjutan:** kirim **seluruh riwayat** di `messages` plus `session_id` dari respons pertama. Server tidak menyimpan chat (sama dengan Streamlit, K07).
- **Stream (`/chat/stream`):** event `token` berisi potongan teks; event `done` berisi jawaban bersih (`answer`), `trace_id`, `route`, dan `tool_calls`. Ganti teks yang mengalir dengan `answer`, karena tawaran penutup baru dipotong di akhir (K74). Event `error` kalau agent gagal.
- **Feedback:** `POST /feedback` dengan `{"trace_id": "...", "thumbs_up": true}` → score `user_feedback` di Langfuse (K36).
- **Kode status:** `401` key salah, `422` isi permintaan tidak valid, `429` batas pemakaian tercapai, `503` OpenRouter/Qdrant/Langfuse gagal.

## 7. Memperbarui dan mematikan

- Kode berubah → jalankan perintah deploy di bagian 4 lagi (revisi baru, URL sama).
- Prompt Langfuse berubah → **tidak perlu deploy ulang**; versi production terbaru terpakai dalam 60 detik (K35).
- Ganti key → `gcloud secrets versions add <NAMA> --data-file=-`, lalu deploy ulang supaya `:latest` dibaca lagi.
- Log: `gcloud run services logs read rakfilm-api --region europe-west2 --limit 50`.
- Hapus: `gcloud run services delete rakfilm-api --region europe-west2`.

Kalau deploy gagal karena izin Cloud Build (`PERMISSION_DENIED` pada service account), berikan peran `roles/run.builder` ke service account Compute Engine yang sama seperti di bagian 3, lalu ulangi.
