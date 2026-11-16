# Deploy Rakfilm API ke Google Cloud Run dengan Docker

`server.py` (FastAPI) membungkus agent yang sama dengan app Streamlit: supervisor + `rag_agent` + `data_agent`. Alurnya: **image Docker dibangun dan diuji di Mac → di-push ke Artifact Registry → dijalankan Cloud Run**. Image yang lolos uji di Mac adalah image yang sama persis dengan yang berjalan di GCP. Alasan dan pilihan desainnya ada di K82 (`notes/keputusan-desain.md`).

Semua langkah dibungkus satu skrip: `bash scripts/deploy_gcp.sh <langkah>`. Jalankan tanpa argumen untuk melihat daftarnya.

## 0. Isi paket

| File | Fungsi |
|---|---|
| `server.py` | API: `GET /health`, `POST /chat`, `POST /chat/stream` (SSE), `POST /feedback`, dokumentasi di `/docs` |
| `Dockerfile` | `python:3.12-slim`, pasang dependency dari file kunci, user non-root, port dari `$PORT` |
| `requirements-server.txt` | 10 dependency **langsung** server (tanpa streamlit dan pillow). File inilah yang diubah kalau menambah paket |
| `requirements-server.lock` | **75 paket** (langsung + turunan) dengan versi pasti, disamakan dengan `.venv` yang teruji. Dipakai `Dockerfile` |
| `scripts/deploy_gcp.sh` | langkah `lock`, `build`, `run`, `test`, `setup`, `secrets`, `push`, `deploy`, `all`, `url`, `logs` |
| `.dockerignore` | whitelist: hanya `app/`, `data/`, `server.py`, `requirements-server.lock` yang masuk build |
| `.gcloudignore` | hanya untuk jalur alternatif tanpa Docker lokal (bagian 8) |

**Kenapa ada file kunci?** `requirements-server.txt` hanya mengunci 10 paket utama. Paket turunannya (`openai`, `langchain-core`, `qdrant-client`, dan lain-lain) akan diambil versi terbaru setiap kali build. Saat file kunci pertama kali dibuat tanpa batasan, 12 paket turunan sudah lebih baru daripada yang teruji, misalnya `langchain-core` 1.7.6 → 1.8.1 dan `openai` 3.46 → 3.51. Itulah "masalah dependency": build bulan depan bisa berbeda dari build hari ini. File kunci menutupnya, dan Docker memastikan Python serta sistem operasinya juga sama.

**Rahasia tidak pernah masuk image.** Di Mac, nilainya diberikan saat container jalan (`--env-file .env`); di Cloud Run, nilainya diambil dari Secret Manager.

## 1. Pasang Docker Desktop (sekali)

1. Unduh **Docker Desktop for Mac – Apple silicon** dari <https://docs.docker.com/desktop/setup/install/mac-install/>. Mac ini memakai chip Apple (arm64).
2. Buka file `.dmg`, seret **Docker** ke folder **Applications**, lalu buka Docker dari Applications.
3. Setujui lisensi (gratis untuk pemakaian pribadi dan pendidikan), lalu masukkan password Mac saat diminta.
4. Di **Settings → General**, pastikan **Use Rosetta for x86_64/amd64 emulation on Apple Silicon** menyala. Cloud Run memakai Linux x86, dan Rosetta membuat build untuk platform itu jauh lebih cepat.
5. Cek di terminal: `docker version` harus menampilkan bagian **Client** dan **Server**.

**Yang terpasang di Mac ini (16 Nov): Colima, bukan Docker Desktop.** Docker Desktop meminta password admin di jendela GUI, jadi Claude memasang Colima, yang tidak membutuhkannya. Colima menjalankan Docker Engine asli di VM Linux ringan (virtualisasi bawaan macOS). Perintah `docker` sama persis, jadi skrip dan langkah di bawah tidak berubah. Semua file dipasang tanpa Homebrew:

| Komponen | Versi | Lokasi |
|---|---|---|
| `docker` CLI | 29.10.0 | `~/.local/bin/docker` |
| `colima` | 0.10.3 | `~/.local/bin/colima` |
| `lima` (pengelola VM) | 2.3.0 | `~/.local/bin/limactl`, `~/.local/share/lima` |
| `docker buildx` | 0.39.0 | `~/.docker/cli-plugins/docker-buildx` |

Perintah sehari-hari:

```bash
colima start      # nyalakan mesin Docker (perlu setelah Mac restart); VM: 4 CPU, 6 GB RAM, disk 30 GB
colima status     # cek menyala atau tidak
colima stop       # matikan supaya RAM kembali lega
```

Rosetta belum terpasang (memasangnya butuh password admin), jadi build `linux/amd64` diemulasi QEMU di dalam VM. Hasilnya sama, hanya build pertama lebih lambat. Kalau suatu saat Docker Desktop dipasang, jalankan `colima stop` dulu supaya keduanya tidak berebut perintah `docker`.

## 2. Build dan uji image di Mac

Dari akar repo:

```bash
bash scripts/deploy_gcp.sh build    # docker build --platform linux/amd64 -t rakfilm-api:local .
bash scripts/deploy_gcp.sh run      # container jalan di http://localhost:8080, membaca .env
```

Build pertama ±3 menit di Mac ini (diukur 2:54), karena 75 paket diunduh dan dipasang lewat emulasi amd64. Hasil: image `linux/amd64` ±128 MB. Build berikutnya setelah mengubah kode hanya beberapa detik, karena lapisan dependency di-cache selama file kunci tidak berubah.

Biarkan terminal itu menyala. Di **terminal kedua**:

```bash
bash scripts/deploy_gcp.sh test     # /health, /docs, lalu satu pertanyaan sungguhan (±Rp30)
```

Hasil yang diharapkan:

```
{"status":"ok"}   <- /health
200   <- /docs
jawaban : Sutradara film Parasite (judul asli Gisaengchung) adalah Bong Joon Ho.
rute    : supervisor -> data_agent
tool    : get_movie_details, get_movie_details
trace_id: ...
```

Buka juga <http://localhost:8080/docs> di browser untuk mencoba endpoint satu per satu. Hentikan container dengan `Ctrl+C` di terminal pertama.

## 3. Siapkan Google Cloud CLI (sekali)

1. Pasang tanpa Homebrew: unduh arsip **macOS ARM** dari <https://cloud.google.com/sdk/docs/install>, ekstrak ke folder rumah, jalankan `./google-cloud-sdk/install.sh`, lalu buka terminal baru.
2. Buat project di <https://console.cloud.google.com> dan aktifkan billing. Cloud Run punya kuota gratis bulanan, jadi untuk demo biayanya hampir nol. Yang mungkin tertagih hanya penyimpanan image di Artifact Registry di atas 0,5 GB, beberapa sen dolar per bulan; hapus tag lama kalau menumpuk.
3. Masuk dan pilih project:

```bash
gcloud auth login
gcloud config set project <PROJECT_ID>
```

## 4. Siapkan GCP dan rahasia (sekali)

```bash
bash scripts/deploy_gcp.sh setup    # aktifkan API, repository Docker "rakfilm", izin docker push, izin baca secret
bash scripts/deploy_gcp.sh secrets  # 5 rahasia dari .env -> Secret Manager, + API_KEY acak
```

`secrets` tidak menampilkan nilai apa pun. Kalau dijalankan lagi, ia menambah versi baru untuk lima rahasia dari `.env`, sedangkan `API_KEY` yang sudah ada tidak diganti. `QDRANT_URL` ikut disimpan sebagai secret karena alamat cluster sengaja tidak ditulis di repo publik.

## 5. Push dan deploy

```bash
bash scripts/deploy_gcp.sh push     # tag image lokal -> europe-west2-docker.pkg.dev/<PROJECT_ID>/rakfilm/rakfilm-api:<commit>
bash scripts/deploy_gcp.sh deploy   # gcloud run deploy --image ...
bash scripts/deploy_gcp.sh test cloud
```

Atau keempat langkah sekaligus (build, push, deploy, test): `bash scripts/deploy_gcp.sh all`.

Tag image = hash commit git (`git rev-parse --short HEAD`), jadi setiap revisi Cloud Run bisa ditelusuri ke kode yang membangunnya. Commit dulu sebelum push supaya tag-nya bermakna.

Pengaturan `deploy` dan alasannya:

| Opsi | Alasan |
|---|---|
| `europe-west2` (London) | Qdrant ada di `eu-west-2` (London) dan Langfuse di EU. Satu pertanyaan memicu beberapa panggilan ke keduanya, jadi server dekat backend lebih cepat daripada server dekat pengguna. Ganti dengan `REGION=asia-southeast2 bash scripts/deploy_gcp.sh ...` kalau perlu |
| `--max-instances 1` | Penghitung kuota (`app/quota.py`, K68: 30/sesi, 150/jam) hidup di memori proses. Satu instance = batasnya berlaku global, dan biaya OpenRouter tetap terkendali |
| `--min-instances 0` | Tidak ada biaya saat sepi. Harganya *cold start* ±5–10 detik di pertanyaan pertama |
| `--memory 1Gi` | pandas + LangChain + dua CSV; 512 MiB terlalu mepet |
| `--timeout 120` | Satu jawaban ±10–20 detik; ada ruang kalau OpenRouter lambat |
| `--allow-unauthenticated` | Cloud Run tidak meminta login Google. Yang menjaga API adalah header `X-API-Key` (secret `API_KEY`). `/health` dan `/docs` tetap terbuka |

## 6. Memakai API

```bash
URL=$(bash scripts/deploy_gcp.sh url)
KEY=$(gcloud secrets versions access latest --secret API_KEY)
curl -s -X POST $URL/chat -H "X-API-Key: $KEY" -H 'content-type: application/json' \
  -d '{"messages":[{"role":"user","content":"Top 3 film Nolan"}]}'
```

- **Percakapan lanjutan:** kirim **seluruh riwayat** di `messages`, plus `session_id` dari respons pertama. Server tidak menyimpan chat (sama dengan Streamlit, K07).
- **Stream (`/chat/stream`):** event `token` berisi potongan teks. Event `done` berisi jawaban bersih (`answer`), `trace_id`, `route`, dan `tool_calls`; ganti teks yang mengalir dengan `answer`, karena tawaran penutup baru dipotong di akhir (K74). Event `error` dikirim kalau agent gagal.
- **Feedback:** `POST /feedback` dengan `{"trace_id": "...", "thumbs_up": true}` menjadi score `user_feedback` di Langfuse (K36).
- **Kode status:** `401` key salah, `422` isi permintaan tidak valid, `429` batas pemakaian tercapai, `503` OpenRouter/Qdrant/Langfuse gagal.

## 7. Memperbarui

| Yang berubah | Langkah |
|---|---|
| Kode (`server.py`, `app/`) | commit, lalu `bash scripts/deploy_gcp.sh all` |
| Dependency | ubah `requirements-server.txt`, pasang juga di `.venv`, lalu jalankan `lock`, `build`, `run`, `test` di Mac, dan baru kemudian `push` dan `deploy` |
| Prompt Langfuse | **tidak perlu** deploy ulang; versi production terbaru terpakai dalam 60 detik (K35) |
| Salah satu key | ubah `.env`, jalankan `secrets`, lalu `deploy` (supaya `:latest` dibaca lagi) |

Log: `bash scripts/deploy_gcp.sh logs`. Hapus layanan: `gcloud run services delete rakfilm-api --region europe-west2`.

## 8. Kalau ada masalah

| Gejala | Penyebab dan perbaikan |
|---|---|
| `docker belum terpasang` / `Cannot connect to the Docker daemon` | Docker Desktop belum dipasang atau belum dibuka. Buka aplikasinya, tunggu ikon paus berhenti bergerak |
| Cloud Run: `exec format error` atau container gagal start | Image dibangun untuk ARM. Selalu build lewat skrip, yang memakai `--platform linux/amd64` |
| `denied: Permission ... artifactregistry` saat push | Jalankan `setup` lagi (bagian `configure-docker`), atau `gcloud auth login` ulang |
| Cloud Run: `Permission denied on secret` | Izin secret belum terpasang: jalankan `setup` lagi |
| `/chat` menjawab 503 | Lihat `logs`. Biasanya kuota OpenRouter habis, cluster Qdrant tertidur (free tier), atau ada key yang salah |
| Port 8080 sudah dipakai | Hentikan container atau server lama (`docker ps`, `docker stop rakfilm-api`) |

**Alternatif tanpa Docker di laptop:** `gcloud run deploy rakfilm-api --source . --region europe-west2` (ditambah flag yang sama dengan langkah `deploy`). Kode diunggah, lalu Cloud Build membangun image dari `Dockerfile` yang sama di server Google. Hasilnya tetap container, tapi image tidak bisa diuji di Mac sebelum dikirim.
