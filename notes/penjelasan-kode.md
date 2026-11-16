# Penjelasan Kode: Bahan Belajar dan Video

> Untuk memahami dan menjelaskan ulang setiap file. Diperbarui setiap kali file baru selesai.
> Isi per file: **tugasnya**, **fungsi dan baris penting**, **pertanyaan yang mungkin ditanyakan** beserta jawabannya, dan **kalimat siap pakai untuk video**.
> Alasan memilih satu cara dibanding cara lain ada di `keputusan-desain.md` (kode K01, K02, ...).

## Daftar isi
1. [Persiapan: `.env` dan environment](#1-persiapan-env-dan-environment)
2. [`scripts/check_connections.py`](#2-scriptscheck_connectionspy)
3. [`app/data.py`](#3-appdatapy)
4. [`app/config.py`](#4-appconfigpy)
5. [`scripts/ingest.py`](#5-scriptsingestpy)
6. [`app/tools.py`](#6-apptoolspy)
7. [`app/agent.py`](#7-appagentpy)
8. [`streamlit_app.py`](#8-streamlit_apppy)
11. [`scripts/eval.py`: set uji](#11-scriptsevalpy-set-uji-14-pertanyaan-k60)
12. [`scripts/fetch_people.py` dan `translate_people.py`: data orang film](#12-data-orang-film-k69-k70)
13. [`get_person_info` dan panel orang](#13-get_person_info-dan-panel-orang-k71)

---

## 1. Persiapan: `.env` dan environment

### Kenapa ada dua file env?

| | `.env` | `.env.example` |
|---|---|---|
| Isi | **Key asli** | Hanya **nama variabel**, nilainya kosong |
| Masuk GitHub? | **Tidak** (ada di `.gitignore`) | **Ya**, sengaja |
| Dibaca oleh | Kode (`load_dotenv()`) | Manusia yang meng-clone repo |

Analogi: `.env.example` adalah **formulir kosong**, `.env` adalah **formulir yang sudah Anda isi**. Formulir kosong dibagikan, formulir yang terisi disimpan sendiri.

### Kenapa conda env Python 3.12?
Python bawaan laptop adalah 3.14, yang terlalu baru dan berisiko belum didukung library. Env `capstone3` memisahkan library capstone dari project lain. Versi library dikunci di `requirements.txt` supaya laptop dan Streamlit Cloud memasang versi yang sama persis (K19).

> 🎬 **Untuk video:** "Semua key saya simpan di `.env` yang tidak ikut ke GitHub. Repo hanya berisi `.env.example`, yang memberi tahu variabel apa saja yang harus diisi."

---

## 2. `scripts/check_connections.py`

### Tugasnya
Memastikan ketiga layanan (OpenRouter, Qdrant, Langfuse) tersambung **sebelum** data diunggah. Isi key tidak pernah dicetak.

### Fungsi penting

| Fungsi | Yang dicek |
|---|---|
| `check_env()` | Semua variabel wajib di `.env` terisi |
| `check_embedding()` | Vektor berukuran 1536, dan "a thief who enters people's dreams" paling mirip dengan Inception |
| `check_qdrant()` | Bisa terhubung dan melihat daftar collection |
| `check_langfuse()` | `auth_check()` berhasil |

**Baris kunci:**
```python
OpenAIEmbeddings(..., base_url="https://openrouter.ai/api/v1", check_embedding_ctx_length=False)
```
`check_embedding_ctx_length=False` membuat teks dikirim apa adanya, bukan diubah dulu jadi token ID. Dokumentasi OpenRouter hanya menyebut input berupa teks (K11).

### Hasil nyata (23 Okt)
```
cosine('a thief who enters people's dreams', Inception)    = 0.588
cosine('a thief who enters people's dreams', The Prestige) = 0.226
cosine('a thief who enters people's dreams', Interstellar) = 0.211
```

### Pertanyaan yang mungkin ditanyakan
**T: Apa itu cosine similarity?**
J: Ukuran kemiripan arah dua vektor, dengan rentang -1 sampai 1. Makin mendekati 1, makin mirip maknanya. Rumusnya: hasil kali titik (*dot product*) dibagi perkalian panjang kedua vektor (Sesi 01).

**T: Kenapa query pencarian dibuat dalam bahasa Inggris?**
J: Overview IMDB berbahasa Inggris. Uji kami: query Inggris memberi skor 0,588, query Indonesia hanya 0,390, untuk film yang sama (K12).

> 🎬 **Untuk video:** "Sebelum mengunggah data, saya cek dulu koneksi ketiga layanan. Ini juga membuktikan embedding-nya masuk akal: kalimat tentang pencuri mimpi paling mirip dengan Inception."

---

## 3. `app/data.py`

### Tugasnya
Membaca CSV, membersihkannya, dan memberikan data bersih ke `ingest.py` (untuk Qdrant) dan `tools.py` (untuk statistik). Karena pembersihan **hanya ditulis di sini**, angka di Qdrant dan di statistik pasti sama.

### Fungsi-fungsinya

| Fungsi | Tugas |
|---|---|
| `load_movies()` | Baca CSV sekali, bersihkan, kembalikan DataFrame 1.000 × 14 |
| `_poster_300px(url)` | Ganti thumbnail 67 px dengan versi 300 px |
| `all_genres()` | Daftar 21 genre unik, untuk membatasi pilihan LLM |
| `to_records(df)` | DataFrame → list of dict siap JSON (nilai kosong → `None`) |

### Baris penting

**`@lru_cache(maxsize=1)`**: CSV hanya dibaca **sekali**. Panggilan berikutnya mengambil dari memori. Tanpa ini, setiap pertanyaan user akan membaca file ulang.

**Perbaikan Apollo 13**: tahunnya berisi "PG". Diperbaiki ke 1995 **sebelum** `.astype(int)`; kalau tidak, konversinya error.

**Kolom yang dibangun ulang:**

| Kolom | Dari | Kenapa |
|---|---|---|
| `id` | nomor baris | Judul tidak unik (Drishyam 2013 dan 2015) |
| `genres` | `"Action, Crime"` → `["Action", "Crime"]` | Bisa difilter per genre |
| `runtime_min` | `"142 min"` → `142` | Bisa dihitung dan diurutkan |
| `stars` | Star1–4 → satu list | Satu tempat untuk mencari aktor |
| `meta_score`, `gross_usd` | tipe `Int64` | Lihat pertanyaan di bawah |
| `poster` | 67 px → 300 px | Kartu film di UI terlihat tajam |

**`_poster_300px`** memakai regex: bagian `._V1_...jpg` di akhir URL diganti `._V1_SX300.jpg`, sehingga server Amazon mengirim versi 300 piksel. Garis bawah di depan nama menandai "fungsi bantu internal".

**`to_records`**: JSON tidak mengenal `NaN`. Tanpa konversi ke `None`, film seperti *Soorarai Pottru* (tanpa metascore dan gross) membuat upload ke Qdrant error. `isinstance(value, list)` diperlukan karena `pd.isna()` tidak bisa dipakai langsung pada list.

### Pertanyaan yang mungkin ditanyakan

**T: Kenapa `meta_score` memakai `Int64`, bukan `int` atau `float`?**

J: Metascore adalah angka bulat, tapi 157 film tidak punya nilai.

| Pilihan | Hasil (diuji 23 Okt) |
|---|---|
| `int` | ❌ Error: *"Cannot convert non-finite values (NA) to integer"* |
| `float` | Bisa, tapi nilainya jadi `80.0`, `100.0` |
| Kosong diisi 0 | Rata-rata turun dari **77,97** ke **65,73**, jadi datanya bohong |
| **`Int64`** ✅ | `80`, `100`, dan yang kosong tetap kosong |

Cara mengingat: **`int` = bulat, wajib ada isi. `Int64` (I besar) = bulat, boleh kosong.** `gross_usd` sama (169 film kosong).

**T: Kenapa id memakai nomor baris, bukan judul?**
J: Ada dua film berjudul "Drishyam" (2013 dan 2015). Kalau judul dijadikan id, film kedua akan menimpa film pertama di Qdrant.

**T: Kenapa tidak membersihkan data langsung di `ingest.py`?**
J: Karena `tools.py` juga butuh data bersih yang sama. Kalau pembersihan ditulis dua kali, angkanya bisa berbeda tanpa ketahuan (kritik diri, temuan #4).

> 🎬 **Untuk video:** "`data.py` adalah satu-satunya tempat pembersihan data. Contohnya metascore: saya simpan sebagai `Int64` karena nilainya bulat tapi ada 157 film kosong. Kalau kosongnya diisi nol, rata-ratanya turun dari 78 ke 66. Jadi datanya saya biarkan kosong, tidak dipalsukan."

---

## 4. `app/config.py`

### Tugasnya
Satu tempat untuk membaca konfigurasi dan membuat klien yang dipakai bersama. Untuk sekarang: embedding. Klien LLM menyusul.

### Fungsi-fungsinya

| Fungsi | Tugas |
|---|---|
| `env(name)` | Ambil variabel dari `.env`. Kalau kosong, berhenti dengan pesan yang jelas: variabel mana yang harus diisi, dan di mana |
| `get_embeddings()` | Membuat `OpenAIEmbeddings` untuk `text-embedding-3-small` lewat OpenRouter |

**`load_dotenv()`** membaca file `.env` ke variabel lingkungan. Di Streamlit Cloud tidak ada file `.env`, tapi Secrets di sana juga tersedia sebagai variabel lingkungan, jadi `os.getenv` bekerja di kedua tempat tanpa kode tambahan.

### Pertanyaan yang mungkin ditanyakan
**T: Kenapa tidak memakai `try/except` seperti `main.py` kelas?**
J: `except:` kosong menyembunyikan penyebab error. Di `main.py` kelas, kalau satu variabel hilang, cabang `except`-nya justru ikut error. `env()` langsung menyebut nama variabel yang kosong (K15).

> 🎬 **Untuk video:** "Semua konfigurasi dibaca di `config.py`. Kalau ada key yang lupa diisi, aplikasi langsung memberi tahu variabel mana yang kosong."

---

## 5. `scripts/ingest.py`

### Tugasnya
**Fase offline**: mengubah 1.000 film menjadi vektor dan menyimpannya di Qdrant Cloud. Cukup dijalankan sekali, dari folder root project:
```
python -m scripts.ingest
```
`-m` artinya menjalankan file sebagai **modul**. Dengan cara ini Python mengenali folder `app/`, sehingga `from app.data import ...` bisa dipakai.

### Alurnya
```
data.py (1.000 film bersih)
  → build_documents(): 1 film = 1 Document
  → from_documents(): buat collection + embed + upload
  → create_payload_indexes(): index genre dan tahun
  → laporan: jumlah point, dimensi, jarak
```

### Fungsi-fungsinya

| Fungsi | Tugas |
|---|---|
| `build_documents()` | Membuat 1.000 `Document`. `page_content` = teks yang di-embed, `metadata` = semua data film |
| `create_payload_indexes()` | Index untuk `metadata.genres` (keyword) dan `metadata.year` (integer) |
| `main()` | Menjalankan semuanya dan mencetak laporan |

### Baris penting

**Isi `page_content` (yang di-embed):**
```python
text = f"{movie['title']}. {', '.join(movie['genres'])}. {movie['overview']}"
# "Inception. Action, Adventure, Sci-Fi. A thief who steals corporate secrets ..."
```
Hanya judul, genre, dan overview. Sutradara dan aktor tetap disimpan di `metadata`, tapi tidak di-embed (K13). Kata Pak Herman di Sesi 12: **yang diubah ke vektor hanya `page_content`; metadata ikut disimpan sebagai payload.**

**Satu panggilan untuk tiga pekerjaan** (pola Sesi 12 Bab 6B):
```python
QdrantVectorStore.from_documents(documents, get_embeddings(), ids=ids, ...,
                                 batch_size=100, force_recreate=True)
```
- Membuat collection. Ukurannya otomatis 1536, mengikuti model embedding.
- Meng-embed 1.000 teks, dikirim per **100** teks dalam satu request (`batch_size`).
- Meng-upload vektor + payload.

| Parameter | Arti |
|---|---|
| `ids=ids` | Id point = nomor baris film (K21) |
| `force_recreate=True` | Hapus collection lama lalu buat baru, supaya aman dijalankan ulang (K21) |
| `prefer_grpc=True` | Sama dengan kelas: protokol gRPC, pengiriman lebih cepat |

**Laporan akhir:** LangChain menyimpan vektor dengan **nama kosong** (`""`), sehingga konfigurasi vektornya berbentuk dict. Karena itu ada `vectors[""]`. Ini ketahuan saat percobaan pertama error, dan kemudian diperbaiki.

### Hasil nyata (23 Okt)
```
Selesai: collection 'imdb_movies' berisi 1000 point, 1536 dimensi, jarak Cosine.
durasi: 38.6 detik
```

### Uji pencarian setelah ingest

| Uji | Hasil |
|---|---|
| "a thief who enters people's dreams to steal secrets" | **Inception** urutan 1 (0,532), jauh di atas urutan 2 (0,353) |
| "great thriller from the 90s", **tanpa filter** | 3 dari 5 bukan film 90-an (1962, 1951, 1967) |
| Query sama, **filter** Thriller + 1990–1999 | 5 dari 5 tepat: Misery, Lost Highway, Funny Games, Heat, The Usual Suspects |
| Plot Parasite | Gisaengchung urutan 1, tapi selisihnya tipis (0,370 vs 0,368) |
| Plot Spirited Away | Sen to Chihiro urutan 2, kalah dari Porco Rosso karena kata "pigs" |

### Pertanyaan yang mungkin ditanyakan
**T: Kenapa tidak di-chunk seperti di Sesi 13?**
J: Overview terpanjang hanya 313 karakter. Satu film sudah pas jadi satu potongan; memotongnya justru memisahkan kalimat yang saling melengkapi (K08).

**T: Kenapa perlu filter? Bukankah vektor sudah paham "tahun 90-an"?**
J: Tidak. Vektor menangkap **makna cerita**, bukan angka tahun. Buktinya, tanpa filter muncul film tahun 1951 dan 1962. Filter menjamin syarat yang pasti (K04).

**T: Apa jadinya kalau script ini dijalankan dua kali?**
J: Tetap 1.000 point, karena id-nya tetap dan collection dibuat ulang. Dengan id acak (`uuid4`) seperti di notebook kelas, hasilnya 2.000 point duplikat (K21).

**T: Skor 0,532 itu bagus atau jelek?**
J: Yang penting bukan angka mutlaknya, tapi **selisihnya dengan urutan berikutnya**. Inception 0,532 vs urutan 2 0,353 berarti selisihnya jelas. Untuk Parasite, selisihnya hanya 0,002, jadi hasil itu rapuh.

> 🎬 **Untuk video:** "Ingest cukup dijalankan sekali. Setiap film jadi satu vektor dari judul, genre, dan sinopsisnya. Lihat bedanya: tanpa filter, pencarian 'thriller tahun 90-an' memunculkan film tahun 1951. Dengan filter, lima-limanya tepat."

---

## 6. `app/tools.py`

### Tugasnya
Berisi fungsi-fungsi yang **boleh dipanggil agent**: dua tool Qdrant dan dua tool non-RAG.

| Tool | Sumber data | Dipakai untuk |
|---|---|---|
| `search_movies` | Qdrant (RAG) | "film tentang pencuri yang masuk ke mimpi": mencari berdasarkan makna plot |
| `similar_movies` | Qdrant (vektor film) | "film yang mirip Inception": tetangga terdekat dari vektor sebuah film (K34) |
| `get_movie_details` | `data.py` (pandas) | menyebut judul, pertanyaan lanjutan, perbandingan |
| `rank_movies` | `data.py` (pandas) | "paling bagus/terlaris/berapa banyak", seri film, film seorang sutradara atau aktor |
| `get_person_info` | `people.csv` + `data.py` | "siapa Christopher Nolan?": bio Wikipedia, peran, rata-rata rating, dan filmnya di dataset (K71) |

Ketiganya mengembalikan JSON dengan kunci `"movies"` (K28).

### Cara LLM "melihat" sebuah tool
Decorator `@tool` (Sesi 10) mengubah fungsi Python menjadi **skema JSON** yang dikirim ke LLM. Yang dibaca LLM:
- **nama fungsi**: `search_movies`
- **docstring**: kapan tool ini dipakai
- **parameter + tipe + deskripsinya**: dari bagian `Args:` di docstring (`parse_docstring=True`)

Docstring tool ditulis dalam **bahasa Inggris**, karena docstring adalah instruksi untuk LLM, dan bahasanya disamakan dengan data dan query pencarian (K12).

### Baris penting

**Daftar genre yang dikunci:**
```python
Genre = Literal[tuple(all_genres())]
```
`Literal` memberi tahu LLM bahwa nilai `genre` **hanya boleh** salah satu dari 21 genre di dataset. Di skema JSON, ini menjadi `"enum": ["Action", "Adventure", ..., "Western"]`. LLM tidak bisa mengirim "thriller" huruf kecil atau "Sci Fi" (kritik diri #3). Daftarnya diambil dari `data.py`, jadi tidak diketik ulang.

**Koneksi Qdrant dibuat sekali:**
```python
@lru_cache(maxsize=1)
def _vector_store(): return QdrantVectorStore.from_existing_collection(...)
```
`from_existing_collection` (pola Sesi 14) menyambung ke collection yang sudah diisi `ingest.py`, tanpa upload ulang. `@lru_cache` memastikan koneksinya hanya dibuat sekali, saat pertama dipakai.

**Membangun filter:**
```python
models.FieldCondition(key="metadata.genres", match=models.MatchValue(value=genre))
models.FieldCondition(key="metadata.year", range=models.Range(gte=year_from, lte=year_to))
```
`metadata.` karena LangChain menyimpan data film di bawah kunci `metadata` di payload. `gte` = lebih besar atau sama dengan, `lte` = lebih kecil atau sama dengan. Filter hanya ditambahkan kalau LLM mengisinya.

**Output JSON tanpa poster:**
```python
FIELDS_FOR_LLM = ["id", "title", "year", "genres", "rating", ...]
```
LLM mendapat fakta terstruktur (K06). Poster tidak ikut karena tidak berguna untuk menjawab dan hanya memboroskan token. UI mengambil poster sendiri berdasarkan `id` (K25).

**Film mirip (`similar_movies`, K34):**
```python
store.client.query_points(store.collection_name, query=source_id, using=store.vector_name, limit=5, ...)
```
Kalau `query` diisi **id** sebuah point, Qdrant memakai vektor point itu sendiri sebagai query. Tidak perlu memanggil API embedding lagi, dan film asalnya otomatis tidak ikut di hasil. `store.client` adalah `QdrantClient` yang sudah dibuat LangChain, jadi tidak perlu koneksi kedua. `using=store.vector_name` diperlukan karena LangChain memberi nama `""` pada vektornya (ingat bug `vectors[""]` di ingest).

**Skor kemiripan sebagai bukti dokumen (K57):**
```python
hits = _vector_store().similarity_search_with_score(query, k=PAGE_SIZE, offset=offset, filter=...)
return [{**{field: doc.metadata[field] for field in FIELDS_FOR_LLM}, "score": round(score, 3)} for doc, score in hits]
```
`similarity_search_with_score` mengembalikan pasangan `(dokumen, skor)`. Skornya adalah **kemiripan kosinus** antara vektor pertanyaan dan vektor dokumen film (1 = identik). Untuk `similar_movies`, skor sudah ada di `p.score` pada hasil `query_points`. Skor ikut masuk ke JSON hasil tool, lalu `summarize_run()` di `streamlit_app.py` mengumpulkan judul, tahun, skor, dan sinopsis menjadi `docs`, dan `show_details()` menampilkannya di dalam expander tool call. Ini memenuhi syarat Pak Herman bahwa UI harus menunjukkan **tool call dan dokumen yang dipakai**. Tool `rank_movies` tidak punya dokumen atau skor, karena hasilnya dihitung dari tabel, jadi expander-nya tetap berisi daftar judul.

**Reranker: dua tahap pencarian (K58), di `app/rerank.py`:**
```python
hits = store.similarity_search_with_score(query, k=15, offset=offset, filter=...)      # tahap 1: Qdrant, cepat
ranked = rerank(query, [doc.page_content for doc, _ in hits], PAGE_SIZE) or [(i, None) for i in range(PAGE_SIZE)]   # tahap 2
```
Pencarian vektor membandingkan **satu vektor per dokumen** (bi-encoder): cepat, tapi kasar, karena pertanyaan dan dokumen dijadikan angka secara terpisah. Reranker (**cross-encoder**) membaca **pertanyaan dan dokumen bersamaan**, jadi lebih teliti tapi lebih lambat. Karena itu dipakai bertahap: Qdrant memilih 15 kandidat, reranker memilih 5 terbaik dan memberi skor relevansi 0 sampai 1.
- `or [(i, None) ...]` adalah **cadangan**: kalau `rerank()` mengembalikan `None` (jaringan atau kuota bermasalah), 5 pertama menurut vektor dipakai dan pencarian tetap jalan.
- Hasil uji (8 + 12 pertanyaan): reranker menaikkan film relevan dari peringkat bawah, misalnya *Paprika* (#6 → #2) untuk "pencuri masuk mimpi" dan *The Exorcist* serta *Get Out* untuk "scary movie". Satu kasus memburuk sedikit: *WALL·E* turun dari #2 ke #4 untuk "robot jatuh cinta".
- Skor reranker tidak seragam untuk semua jenis pertanyaan. Pertanyaan suasana yang samar ("bikin menangis") skornya rendah semua (maks 0,02) padahal hasilnya wajar. Jadi skor ditampilkan sebagai informasi, bukan batas keras. Yang konsisten hanya: kalau **semua** skor 0,00 (pertanyaan adegan atau kutipan), memang tidak ada yang cocok.
- Model: `qwen/qwen3-reranker-8b`. Model Cohere dan Voyage ditolak akun karena setelan Zero Data Retention di OpenRouter.

**Pertanyaan adegan atau kutipan (K59):**
```python
describes_scene: bool | None = None   # parameter tool: "true kalau pengguna menanyakan satu adegan, momen, atau kutipan"
if movies and (describes_scene or all(m["rerank_score"] is not None and m["rerank_score"] <= WEAK_MATCH for m in movies)):
    result["note"] = SCENE_NOTE
```
Dataset hanya punya sinopsis singkat, jadi film tidak boleh diklaim "memiliki adegan X". Aturan itu sudah ada di system prompt, tapi `gpt-4.1-mini` sering mengabaikannya. Yang dipatuhi model adalah **skema tool**: parameter `describes_scene` ikut terkirim sebagai bagian dari deskripsi tool (docstring `Args:`), jadi model mengisinya sendiri. Kalau `true`, hasil tool membawa `note` berisi perintah membuka jawaban dengan "dicocokkan hanya dari sinopsis, tidak bisa memastikan ada adegannya". Perintah di hasil tool jauh lebih dipatuhi daripada aturan di prompt, karena ada tepat di depan model saat ia menulis jawaban.
Skor reranker sempat dicoba sebagai pemicu, tapi gagal: skornya bergantung kata-kata query ("man dancing on stairs" 0,00 vs "a scene with a man dancing on stairs" 0,08 untuk hasil yang sama-sama salah). Skor itu hanya dipakai sebagai cadangan di `WEAK_MATCH` (semua skor ≤ 0,01).

**Filter bersama (`_qdrant_filter`):** filter genre dan tahun dipakai oleh `search_movies` dan `similar_movies`, jadi kodenya ditulis sekali saja.

**Normalisasi judul (`normalize`):**
```python
unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode()  # Amélie -> Amelie
re.sub(r"[^a-z0-9]+", " ", text.lower().replace("&", " and "))         # WALL·E -> wall e
ROMAN.get(word, word)                                                    # part ii -> part 2
```
`NFKD` memecah `é` menjadi `e` + tanda aksen, lalu `encode("ascii", "ignore")` membuang tanda aksennya. Regex mengganti semua karakter selain huruf dan angka dengan spasi. Judul di dataset **dan** ketikan user dinormalisasi dengan cara yang sama, jadi keduanya bisa dibandingkan apa adanya.

**Pencarian judul (`find_title`), 4 lapis (K18, K30):**
```python
partial = titles.map(lambda t: set(words) <= set(t.split()))
```
`<=` pada `set` berarti "himpunan bagian": **semua** kata dari query ada di judul. `"dark knight"` ⊆ `"the dark knight rises"`. Judul yang persis sama juga lolos di sini, lalu diberi label `exact` dan ditaruh paling atas. Pencarian tidak berhenti di judul persis, supaya "Star Wars" tetap membawa Episode V–VII (K30).
```python
difflib.get_close_matches(w, t.split(), n=1, cutoff=0.8)
```
Lapis typo, dipakai kalau lapis sebelumnya kosong. Setiap kata query harus punya kata yang **mirip ≥ 80%** di judul (`poter` ↔ `potter` = 91%). `difflib` adalah library bawaan Python, jadi tidak perlu instal apa-apa. Kalau tetap tidak ketemu, tool mengembalikan 3 judul termirip, ditambah `hint` (lapis 4).

**`rank_movies` = filter pandas bertingkat:**
```python
df = load_movies().dropna(subset=[sort_by])
if genre: df = df[df["genres"].map(lambda genres: genre in genres)]
...
top = df.sort_values(sort_by, ascending=(order == "lowest")).head(limit)
```
Setiap filter hanya dipasang kalau LLM mengisinya, sama seperti `search_movies`. `dropna` membuang film yang kolom urutannya kosong (misalnya `gross_usd` kosong untuk 169 film), supaya urutannya tidak kacau. `matching_count` dihitung **sebelum** `head`, jadi "ada berapa film horor?" terjawab 32, bukan 5.

### Hasil uji (23 Okt)
| Ketikan user | Hasil |
|---|---|
| `inception`, `INTERSTELLAR` | exact |
| `shawshank`, `dark knight` | partial (The Dark Knight + Rises) |
| `the matrx`, `harry poter`, `dark night` | fuzzy |
| `godfather part 2` | partial → The Godfather: Part II (angka Romawi) |
| `Parasite` | not_found + hint → agent mencari `Gisaengchung` → ketemu |
| `rank_movies(title="star wars")` | Episode V (8.7) di urutan 1 |

Setiap pemanggilan butuh sekitar 10–50 ms, karena data ada di memori dan tidak perlu jaringan.

### Pertanyaan yang mungkin ditanyakan
**T: Bagaimana LLM tahu tool mana yang dipanggil?**
J: Dari docstring setiap tool, ditambah satu baris per tool di system prompt. Contohnya, `search_movies` berbunyi "Use this when the user describes what they want to watch. Do not use it to find a movie or a movie series by title". LLM membaca deskripsi semua tool, lalu memilih yang cocok dengan pertanyaan (Sesi 10: tool calling).

**T: Siapa yang menentukan genre "Thriller" dan tahun 1990–1999?**
J: LLM, dari kalimat user "thriller tahun 90-an". Tapi yang **menjalankan** filter adalah kode dan Qdrant. LLM hanya mengusulkan argumen, kode yang memutuskan hasilnya.

**T: Kenapa `get_movie_details` dan `rank_movies` tidak lewat Qdrant?**
J: Keduanya mencari judul atau angka secara **persis**, bukan berdasarkan makna. Pandas bisa melakukannya dengan tepat dan cepat. Embedding malah bisa meleset: pertanyaan "harry poter" lewat `search_movies` sempat melewatkan film Harry Potter yang ratingnya paling tinggi (K30).

**T: Kenapa ada label `match`?**
J: Supaya agent tahu seberapa yakin hasilnya. Kalau labelnya `fuzzy` atau hasilnya lebih dari satu, agent bisa memastikan dulu: "Maksud Anda *The Matrix*?"

> 🎬 **Untuk video:** "Saya punya tiga tool. Satu tool RAG ke Qdrant untuk mencari berdasarkan plot, dan dua tool pandas untuk judul dan peringkat. Saya pernah menemukan bug: 'Star Wars terbaik' dijawab salah karena pencarian berhenti di judul yang persis sama. Ini perbaikannya, dan ini buktinya."

---

## 7. `app/agent.py`

### Tugasnya
Merakit **agent ReAct**: LLM + tools + system prompt dari Langfuse, dan mencatat setiap run ke Langfuse.

### Fungsi-fungsinya

| Fungsi | Tugas |
|---|---|
| `get_agent()` | Ambil prompt `production` dari Langfuse (di-cache SDK 60 detik), kembalikan agent + nomor versi prompt |
| `_build_agent(system_prompt)` | `create_agent(model, tools, system_prompt)`, di-cache per teks prompt (`@lru_cache`) |
| `stream_agent(messages, session_id, run)` | Jalankan agent dengan seluruh riwayat, alirkan teks jawaban; setelah selesai mengisi `run` dengan pesan baru + `trace_id` |
| `send_feedback(trace_id, thumbs_up)` | Simpan 👍/👎 sebagai score di trace Langfuse |

### Baris penting

**System prompt dari Langfuse, bukan hardcode, dan selalu versi terbaru (K35):**
```python
prompt = get_client().get_prompt(PROMPT_NAME)          # label production, cache SDK 60 detik
return _build_agent(prompt.compile()), prompt.version  # agent di-cache per teks prompt
```
`get_prompt` mengambil versi berlabel `production` (Sesi 17). Versi awal memakai `@lru_cache` langsung di `get_agent()`, sehingga prompt baru baru terpakai setelah app restart. Sekarang cache-nya **per teks prompt**: selama prompt sama, agent yang sama dipakai ulang; begitu label production dipindah ke versi baru, dalam ≤60 detik agent baru dibuat otomatis.

**Tracing ke Langfuse:**
```python
config = {"callbacks": [handler], "metadata": {
    "langfuse_session_id": session_id,
    "langfuse_tags": [f"prompt-v{prompt_version}"],
}}
```
`CallbackHandler` mencatat semuanya: setiap panggilan LLM, setiap tool call beserta argumen dan hasilnya, token, dan waktu. `langfuse_session_id` mengelompokkan satu percakapan menjadi satu **session**. `langfuse_tags` memberi label versi prompt pada setiap trace, sehingga feedback bisa dibandingkan antar versi. Di Langfuse v3 ke atas, keduanya dikirim lewat `metadata`, bukan lewat argumen `CallbackHandler(...)` seperti di slide 27 (K02).

**Streaming dua jalur (K38):**
```python
for mode, data in agent.stream(..., stream_mode=["messages", "updates"]):
    if mode == "messages":            # potongan token → ditampilkan langsung
        if meta["langgraph_node"] == "model" and chunk.content: yield chunk.content
    else:                             # pesan utuh tiap node selesai → untuk tool call & token
        new_messages += update["messages"]
run.update(messages=new_messages, trace_id=handler.last_trace_id)
```
Fungsi ini **generator** (`yield`): Streamlit (`st.write_stream`) menampilkan setiap potongan begitu datang. Ada dua jenis event. `messages` berisi potongan teks; hanya yang berasal dari node `model` yang ditampilkan, bukan dari node `tools`. `updates` berisi pesan utuh (AIMessage dengan `tool_calls` dan `usage_metadata`, serta ToolMessage), sehingga hanya pesan **baru** yang terkumpul, tanpa perlu memotong `[len(messages):]` lagi. Generator tidak bisa mengembalikan nilai ke `st.write_stream`, jadi hasil tambahannya dititipkan ke dict `run` yang dibawa dari pemanggil.

**Feedback ke Langfuse (K36):**
```python
get_client().create_score(trace_id=trace_id, name="user_feedback", value=int(thumbs_up),
                          data_type="BOOLEAN", score_id=f"{trace_id}-feedback")
```
Score menempel pada trace jawaban itu. `score_id` yang tetap membuat klik ulang menimpa nilai lama, bukan menambah score baru.

### Isi satu run
Contoh hasil nyata untuk "thriller tahun 90-an":
```
['ai', 'tool', 'ai']
 │      │      └─ jawaban akhir untuk user
 │      └─ hasil search_movies (JSON 5 film)
 └─ LLM memutuskan: panggil search_movies(genre="Thriller", year_from=1990, year_to=1999)
```
Ini **loop ReAct** (Sesi 10): berpikir → bertindak (tool) → membaca hasil → menjawab.

### Pertanyaan yang mungkin ditanyakan
**T: Kenapa `create_agent`, bukan `create_react_agent`?**
J: `create_react_agent` sudah *deprecated* sejak LangGraph 1.0 dan dipindahkan ke `langchain.agents.create_agent`. Notebook Sesi 10 juga memakai `create_agent` (K01).

**T: Kenapa agent tidak dibuat saat file di-import?**
J: Itu akan mengakses jaringan (Langfuse, Qdrant) begitu file di-import, padahal arahannya modul tidak boleh punya efek samping saat di-import. Agent dibuat saat pertanyaan pertama masuk, lalu dipakai ulang selama prompt tidak berubah (K24, K35).

**T: Feedback 👍/👎 dipakai untuk apa?**
J: Untuk menemukan jawaban buruk dari pengguna sungguhan. Di Langfuse → Scores, filter `user_feedback = 0`, buka trace-nya, lalu lihat tool apa yang dipanggil, dengan argumen apa, dan apa hasilnya. Masalahnya direproduksi di laptop, diperbaiki (docstring, prompt, atau kode), dimasukkan ke set uji, lalu dirilis sebagai versi prompt baru. Karena setiap trace diberi tag `prompt-vN`, rasio 👍 sebelum dan sesudah perbaikan bisa dibandingkan (K36).

**T: Kenapa memilih `gpt-4.1-mini`?**
J: Dari uji 6 model: nano sempat salah menulis judul ("Seance of the Lambs"), DeepSeek berhalusinasi, Gemini lite kena rate limit, gpt-5-mini 3× lebih lambat. gpt-4.1-mini cepat (±4 dtk), teliti, dan murah (<$1 per 1.000 pertanyaan) (K23).

> 🎬 **Untuk video:** "Agent saya dibuat dengan `create_agent`. System prompt-nya tidak ditulis di kode, tapi diambil dari Langfuse. Setiap run dicatat ke Langfuse, dikelompokkan per sesi, dan diberi tag versi prompt. Feedback 👍/👎 dari pengguna masuk ke trace yang sama, jadi saya tahu jawaban mana yang buruk dan dengan versi prompt yang mana."

---

## 8. `streamlit_app.py`

### Tugasnya
Hanya **tampilan**. Semua logika ada di `app/agent.py` (arahan modular Pak Herman). Menampilkan tiga hal wajib: **chat history**, **tool call**, dan **usage**.

### Fungsi-fungsinya

| Fungsi / bagian | Tugas |
|---|---|
| `st.session_state.chat` | Riwayat percakapan yang bertahan selama sesi browser |
| `st.session_state.session_id` | Id acak per sesi, dikirim ke Langfuse |
| `tool_json()` | Baca hasil satu tool sebagai dict (semua tool mengembalikan JSON berkunci `movies`, K28). Kalau isinya pesan error teks biasa, kembalikan dict kosong |
| `tool_status(tool, body)` | Kalimat untuk tool call yang ditolak (query bukan bahasa Inggris), tidak menemukan apa pun (`not_found`), atau perannya dibetulkan (K80). Judul film yang tidak cocok ditulis "Judul tidak cocok", bukan "tidak ada di dataset", karena film non-Inggris tercatat dengan judul aslinya (Spirited Away = Sen to Chihiro no kamikakushi); orang yang tidak ada ditulis "Tidak ada di dataset" (K79) |
| `summarize_run()` | Dari pesan baru, sesuai urutan kerja: **rute supervisor** (`transfer_to_*` → daftar sub-agent), tool call film beserta sub-agent pemanggilnya, judul hasil, jumlah cocok dan rata-rata rating (`rank_movies`), status, film yang ditemukan, dan jumlah token. Tombol oper dan `forward_message` milik supervisor tidak dihitung sebagai tool film (K79) |
| `rank_summary()` | "Hasil: 3 film cocok · rata-rata rating 8,17 · teratas: …", supaya angka di jawaban hitungan bisa dicek (K79) |
| `show_posters()` | Kartu poster (maksimal 5) untuk film yang disebut di jawaban, dengan link "Tonton di mana?" (K37) |
| `show_details()` | Expander berjudul rute, mis. "supervisor → data_agent · 1 tool call", berisi tool call, dokumen, dan hasil; tanpa tool: keterangan "supervisor menjawab sendiri". Lalu baris token dan tombol 👍/👎 |
| `save_feedback()` | Callback saat 👍/👎 diklik → `send_feedback` ke Langfuse |
| `new_chat()` | Callback tombol "Percakapan baru": kosongkan chat, buat `session_id` baru |
| `split_answer()` | Pecah jawaban per baris: baris yang diawali "Judul (tahun)" → kartu, lainnya → teks (K44) |
| `show_answer()` → `movie_cards()` | Gambar teks + kartu film (`app/movie_cards.py`), lalu grid untuk film di dalam paragraf; buka panel kalau ada yang diklik |
| `card_data()` | Siapkan data kartu: judul, tahun, rating, alasan, poster (atau None kalau poster hilang) |
| `movie_dialog()` | Panel detail (`@st.dialog`): sinopsis Indonesia, chip sutradara/pemain, "Tonton di mana?", "Cari yang mirip", Fakta menarik (K40–K43) |
| `ask()` | Dipanggil dari panel: titipkan pertanyaan, lalu `st.rerun()` |
| `load_more()` | Callback "⬇️ Muat 5 film lagi": panggil `search_page`/`similar_page` dengan `offset` berikutnya, tanpa LLM (K45) |
| `shown_ids()` | Id film yang sudah tampil di satu jawaban, supaya "Muat lebih banyak" tidak mengulang |
| `usd_to_idr()` | Kurs USD→IDR harian dari ECB (Frankfurter), di-cache sehari; `None` kalau gagal (K39) |
| `cost_usd()`, `rupiah()` | Hitung biaya dari token, lalu ubah ke format "Rp42" |
| sidebar (atas) | Tombol percakapan baru |
| sidebar (bawah) | Total pertanyaan, token, biaya dalam Rp dan USD, serta sumber kurs. Ditulis di akhir skrip supaya sudah termasuk jawaban terbaru |
| loop `for index, message in ...` | Menggambar ulang chat history setiap rerun |
| `st.chat_input(...) or pending` | Pertanyaan dari kotak ketik **atau** dari tombol contoh di sidebar |
| `st.write_stream(stream_agent(...))` | Menampilkan jawaban potong demi potong, lalu mengembalikan teks lengkapnya |

### Baris penting

**Riwayat lengkap dikirim ke agent:**
```python
history = [{"role": m["role"], "content": m["content"]} for m in st.session_state.chat]
```
Hanya `role` dan `content` yang dikirim. Kolom `details` hanya untuk tampilan. Inilah yang membuat agent ingat percakapan, sesuatu yang tidak dilakukan `main.py` kelas (K07).

**Token dijumlahkan dari semua panggilan LLM:**
```python
"input_tokens": sum((m.usage_metadata or {}).get("input_tokens", 0) for m in ai_messages)
```
Satu pertanyaan bisa memicu 2–3 panggilan LLM (memutuskan tool → menjawab), jadi tokennya dijumlahkan. `usage_metadata` adalah atribut `AIMessage` dari Sesi 09. `or {}` berjaga-jaga kalau ada penyedia model yang tidak mengirim data token.

**Mencocokkan tool call dengan hasilnya:**
```python
tool_results = {m.tool_call_id: json.loads(m.content) for m in new_messages if m.type == "tool"}
```
Setiap tool call punya `id`, dan hasilnya (`ToolMessage`) membawa `tool_call_id` yang sama. Dari situ UI bisa menampilkan "search_movies(...) → Hasil: Misery, Heat, ...".

**Poster hanya untuk film yang benar-benar disebut:**
```python
for title in sorted(found, key=len, reverse=True):                     # judul terpanjang dulu
    match = re.search(rf"{re.escape(title)}\W{{0,3}}\({year}\)", answer)  # "Heat" (1995)
    ...
    answer = answer.replace(title, "\0" * len(title))                    # tutup, panjang tetap
positions = with_year or plain
```
Tool bisa mengembalikan 5–10 film, tapi jawaban mungkin hanya menyebut 3. Hanya film yang disebut di jawaban yang diberi poster, urut sesuai daftar di jawaban. Ada tiga jebakan yang ditemukan saat uji (23 Okt):
1. **Judul di dalam judul.** "Star Wars" ada di dalam "Star Wars: Episode V - ...". Karena itu judul terpanjang dicocokkan dulu, lalu ditutup dengan karakter `\0` sepanjang judulnya. Panjang teks tetap sama, jadi posisi judul lain tidak bergeser.
2. **Frasa umum.** Kalimat "Tiga **Star Wars** dengan rating tertinggi..." bukan penyebutan film Star Wars (1977). Prompt mewajibkan format `Judul (tahun)` (aturan 3), jadi posisi dicari dengan regex judul + tahun. `\W{0,3}` mengizinkan tanda kutip atau `**` di antaranya, misalnya `"Heat" (1995)` atau `**Heat** (1995)`.
3. **Jawaban tanpa tahun.** Kalau tidak ada satu pun judul berformat `Judul (tahun)`, dipakai posisi judul biasa (`plain`). `with_year or plain` berarti: pakai `with_year` kalau tidak kosong, selain itu `plain`.
4. **Judul kembar (uji 24 Okt).** "Drishyam" (2013) dan "Drishyam" (2015) adalah dua film berbeda. Awalnya film dikelompokkan per judul, jadi hanya satu poster yang tampil. Sekarang film dikelompokkan per `id`, dan tahun di regex membedakan keduanya.

**Poster yang sudah dihapus (K33):**
```python
@st.cache_data(ttl=86400, show_spinner=False)
def poster_available(url): ... urlopen(Request(url, method="HEAD"), timeout=3).status == 200
```
90 dari 1.000 poster sudah dihapus dari server Amazon. `HEAD` hanya meminta status tanpa mengunduh gambar. `st.cache_data` menyimpan hasilnya sehari, jadi setiap URL hanya dicek sekali. `except OSError` menangkap semua kegagalan jaringan, karena `HTTPError`, `URLError`, dan timeout adalah turunan `OSError`.

Posternya diambil dari `data.py` lewat `id` (K25), tidak lewat LLM.

**Tombol feedback per jawaban:**
```python
key = f"feedback_{st.session_state.session_id}_{index}"
st.feedback("thumbs", key=key, on_change=save_feedback, args=(key, trace_id))
```
`key` unik per percakapan dan per posisi jawaban. Kalau hanya memakai `index`, pilihan 👍 di percakapan lama akan muncul lagi di jawaban pertama percakapan baru. `on_change` dipanggil Streamlit **sebelum** rerun, dan nilai widget dibaca dari `st.session_state[key]`.

**Kartu di dalam jawaban (K44):**
```python
if len(hits) == 1 and not prefix.strip(" \"'*"):   # baris DIAWALI satu "Judul (tahun)"
    reason = line[match.end():]                      # sisanya = alasan
```
Untuk setiap baris jawaban, `split_answer()` mencari pola "Judul (tahun)" dari film yang ditemukan tool. Kalau baris itu **diawali** judul (setelah nomor daftar, tanda kutip, atau `**` dibuang), baris itu menjadi kartu. Kalau judulnya ada di tengah kalimat, baris tetap teks, karena memotong judul dari tengah kalimat merusak kalimatnya (bug Parasite saat uji). Selama jawaban mengalir, teks tampil biasa di `st.empty()`; setelah selesai, isinya dikosongkan dan diganti tampilan berkartu.

**Kartu yang bisa diklik (K41, `app/movie_cards.py`):**
```python
_MOVIE_CARDS = st.components.v2.component("movie_cards", html=..., css=..., js=...)
card.onclick = () => setTriggerValue("opened", movie.id)                      // JS: kirim id ke Python
opened = movie_cards(cards, layout="list", key=..., on_open=lambda: None)     # Python: id yang diklik, atau None
if opened is not None: movie_dialog(opened)
```
Satu komponen dengan dua tata letak: `"list"` (kartu di dalam jawaban: poster kecil + alasan) dan `"grid"` (deretan poster untuk film yang disebut di paragraf).
`st.image` tidak bisa diklik, jadi grid dibuat sebagai **custom component v2**: HTML, CSS, dan JS kecil di dalam file Python, tanpa build tool. Alurnya:
1. Python mengirim daftar film lewat `data=`.
2. JS menggambar kartu.
3. Saat diklik, JS memanggil `setTriggerValue("opened", id)`, dan Streamlit me-rerun app.
4. `poster_grid()` mengembalikan id itu **hanya pada rerun tersebut**. *Trigger* berbeda dari *state*: trigger otomatis kosong lagi setelah satu rerun, jadi panel tidak terbuka ulang terus-menerus.

CSS-nya meniru Netflix:
- `aspect-ratio: 2/3` + `object-fit: cover` → semua poster sama ukuran, gambar di-crop, bukan gepeng
- `-webkit-line-clamp: 2` + `min-height` → judul maksimal 2 baris, sehingga semua kartu sejajar
- `.card:hover .shade` → lapisan gelap 35% + ikon expand muncul; `:focus-visible` memberi efek yang sama untuk keyboard
- warna dari variabel tema Streamlit (`--st-text-color` dan lainnya), jadi cocok di mode gelap maupun terang

**Panel detail dan "Cari yang mirip" (K40):**
```python
@st.dialog("Detail film", width="large")
def movie_dialog(movie_id): ...
    if similar.button("🔁 Cari yang mirip"):
        st.session_state.pending = f"Film yang mirip {movie['title']}"
        st.rerun()
question = st.chat_input(...) or st.session_state.pop("pending", None)
```
`@st.dialog` mengubah fungsi menjadi jendela modal. Tombol di dalamnya menitipkan pertanyaan lalu memanggil `st.rerun()`, yang menutup panel dan menjalankan ulang app. Di bawahnya, pertanyaan titipan diproses persis seperti ketikan user, lalu agent memilih `similar_movies`. `pop` mengambil sekaligus menghapusnya, jadi tidak terkirim dua kali.

**Biaya dalam Rupiah (K39):**
```python
request = urllib.request.Request(FX_URL, headers={"User-Agent": "imdb-movie-assistant"})
```
Kurs diambil dari ECB lewat Frankfurter, sekali sehari (`st.cache_data(ttl=86400)`). Header User-Agent wajib, karena server menolak (403) request Python tanpa header itu. Formatnya `f"{x:,.0f}".replace(",", ".")`: Python memakai koma sebagai pemisah ribuan, lalu diganti titik sesuai format Indonesia.

### Menjalankan
```
streamlit run streamlit_app.py
```

---

## 9. `app/story.py`: IG Story "Watchlist minggu ini" (K46)

### Tugasnya
Membuat teks dan gambar story 1080×1920 dari 1–4 film di watchlist. Logikanya murni, tanpa Streamlit, jadi bisa diuji sendiri. `streamlit_app.py` hanya memanggil `story_text()` dan `render_story()`.

### Fungsi-fungsinya

| Fungsi | Tugas |
|---|---|
| `story_text(ids, session_id)` | 3 headline + 1 ajakan dari LLM (prompt `story-headline` di Langfuse, JSON mode). Gagal atau tidak valid → `fallback_text()` |
| `fallback_text(movies)` | Aturan cadangan: headline dari genre yang paling sering muncul (`Counter`) |
| `stats_line(movies)` | "4 FILM · 7J 38M · RATING 8,1", dihitung dari data |
| `render_story(ids, headline, cta)` | Gambar PNG dengan Pillow, gaya Pita Film |
| `_fit_headline()` | Cari ukuran huruf terbesar (≤200 px) yang membuat headline muat dalam ≤3 baris |
| `_film_strip()` | Pita film: lubang sproket + poster crop 2:3, lalu dimiringkan 3°. Tema Campur: segmen warna per film |
| `Theme`, `THEMES` | Palet per genre (K48): latar, teks, sorotan, pita, swatch. Urutan list = prioritas |
| `film_theme(movie)` | Tema satu film: tema pertama di `THEMES` yang genrenya dimiliki film (`set & set` = irisan) |
| `auto_theme(movies)` | Tema dominan (`Counter`): muncul di ≥2 film dan tidak seri, selain itu Campur |
| `_logo(color)` | Logo Rakfilm untuk watermark (K53): bentuk dari kanal alfa `rakfilm_mark.png`, diwarnai dengan warna teks tema |

### Baris penting

**Headline otomatis mengecil:**
```python
for size in range(200, 99, -6):            # coba 200 px, 194 px, ... sampai 100 px
    ... bungkus kata per baris selama lebarnya muat ...
    if len(lines) <= 3: return font, lines
```
Headline pendek ("Aksi seru nonstop.") tampil 200 px dalam 2 baris. Headline panjang otomatis mengecil sampai muat dalam 3 baris.

**Pita film miring:**
```python
strip.rotate(3, resample=Image.BICUBIC, expand=True)
canvas.paste(strip, (x, y), strip)
```
Pita digambar lurus di gambar terpisah (RGBA, latarnya transparan), lalu diputar 3° berlawanan arah jarum jam, sama dengan `rotate(-3deg)` di CSS desain R&D. `expand=True` memperbesar kanvas supaya sudutnya tidak terpotong. Argumen ketiga `paste` adalah mask transparansi, jadi sudut kosongnya tidak menutupi latar oranye.

**Teks AI dengan cadangan:**
```python
try:   ... LLM → json.loads → validasi (≥2 headline, ≤6 kata, ada ajakan) ...
except Exception: pass
return fallback_text(movies)
```
Story adalah fitur tambahan, jadi apa pun yang gagal (jaringan, JSON rusak, format salah), pengguna tetap bisa membuat story dari aturan cadangan.

> 🎬 **Untuk video:** "Pengguna menambahkan sampai 4 film ke watchlist, lalu menekan Buat IG story. LLM menulis 3 pilihan headline dari genre filmnya, dengan prompt di Langfuse. Pillow menggambar story 1080×1920 dengan desain yang saya pilih dari 3 prototipe. Watermark di bawah membuat setiap story yang dibagikan menjadi promosi gratis."

> 🎬 **Untuk video:** "Jawaban mengalir kata demi kata. Di bawahnya ada poster film yang disebut, link tempat menonton, tool apa yang dipanggil beserta argumennya, jumlah token, dan tombol 👍/👎 yang masuk ke Langfuse. Di sidebar ada contoh pertanyaan dan total biaya sesi. Riwayat chat dikirim utuh ke agent, jadi saya bisa bertanya lanjutan seperti 'yang kedua siapa sutradaranya?'."

---

## 10. Tampilan Rakfilm: tema, logo, tata letak (K50, K51)

### File yang terlibat
| File | Tugas |
|---|---|
| `.streamlit/config.toml` | Tema: warna mode terang dan gelap, font IBM Plex, sudut 6 px, `enableStaticServing` untuk folder `static/` |
| `static/fonts/` | Anton (wordmark dan judul film) + IBM Plex Mono (story), lisensi OFL. Dipakai app **dan** story |
| `scripts/make_logo.py` | Menggambar logo dengan Pillow → `static/rakfilm_mark.png` |
| `app/movie_cards.py` | Komponen kartu (layout `list`, `grid`, `wall`, `rack`) + `movie_hero` (bagian atas panel detail) |
| `streamlit_app.py` | Sidebar, tampilan awal, chat, panel detail, panel story |

### Baris penting

**Dua mode, satu file:**
```toml
[theme.light]
primaryColor = "#C2410C"
[theme.dark]
primaryColor = "#D2430E"
```
Kalau `[theme.light]` dan `[theme.dark]` sama-sama diisi, Streamlit memunculkan pilihan terang/gelap di menu Settings. Oranye tombol berbeda per mode karena **teks tombol utama Streamlit selalu putih**: oranye logo `#F2531B` hanya 3,5:1 untuk teks putih, sedangkan batas keterbacaan 4,5:1.

**Font sendiri dari `static/`:**
```toml
[[theme.fontFaces]]
family = "Anton"
url = "app/static/fonts/Anton-Regular.ttf"
```
Streamlit menyajikan isi folder `static/` di alamat `app/static/...`. Setelah didaftarkan, font Anton bisa dipakai di seluruh halaman, termasuk di dalam komponen kartu (shadow DOM tetap memakai font yang terdaftar di dokumen).

**Logo sebagai kode:**
```python
draw.rounded_rectangle(box(3, 9, 42, 30), radius=6 * SCALE, fill=ORANGE)   # bingkai
draw.rounded_rectangle(box(x, 12, 4, 3), radius=SCALE, fill=(0, 0, 0, 0))  # lubang transparan
mark = mark.rotate(3, resample=Image.BICUBIC)                              # miring 3°
```
Logo digambar dari koordinat yang sama dengan SVG di mockup (grid 48×48, dikali 10 supaya tajam). Lubangnya transparan, jadi warna latar sidebar (gelap atau terang) yang terlihat melalui lubang itu.

**Tampilan awal hanya saat chat kosong:**
```python
question = st.chat_input("Ceritakan film yang kamu cari…", height=92) or st.session_state.pop("pending", None)
if not st.session_state.chat and not question:
    st.title("Mau nonton apa?") ...
```
`st.chat_input` dipanggil **sebelum** isi halaman, karena kotak chat selalu menempel di bawah layar di mana pun dipanggil. Dengan begitu, saat contoh pertanyaan diklik, tampilan awal langsung hilang di rerun yang sama, tidak berkedip dulu.

**Satu panel per rerun:**
```python
if (opened := rack_click if rack_click is not None else wall_click) is not None:
    movie_dialog(opened)
elif story_click:
    story_dialog()
```
Streamlit hanya bisa membuka satu `st.dialog` dalam satu rerun. Klik dari rak, dinding poster, dan tombol story dikumpulkan dulu, lalu satu panel dibuka di akhir skrip.

**Cadangan pencocok kartu (K64), di `split_answer`:**
```python
for movie in by_length[::-1]:
    if movie["id"] not in carded and movie["id"] not in leftover and re.search(re.escape(movie["title"]), answer):
        leftover.append(movie["id"])
```
Pola utama hanya mengenali "Judul (tahun)". Kalau agent menulis "Parasite (judul asli Gisaengchung, 2019)", polanya tidak cocok dan film tidak mendapat kartu. Cadangan ini mencari **judul saja** di jawaban: film hasil tool yang judulnya disebut tapi belum menjadi kartu ditaruh di grid di bawah jawaban. Film hasil tool yang tidak disebut di jawaban tidak ikut. `[::-1]` membalik urutan panjang-ke-pendek supaya urutannya mengikuti hasil tool.

**Hover ala Netflix (K52), di `app/movie_cards.py`:**
```css
.card:hover .frame img { transform: scale(1.06); }
.card:hover .frame { box-shadow: 0 10px 24px rgba(0, 0, 0, 0.45); }
```
`.frame` punya `overflow: hidden`. Jadi poster membesar **di dalam** bingkainya, tidak menabrak kartu sebelah, dan bayangannya membuat kartu terlihat terangkat. Kalau pengguna menyalakan "kurangi animasi" di sistem operasinya, `prefers-reduced-motion` mematikan efek ini.

**Latar kaca saat kartu disorot (K54):**
```css
.glass { inset: -30px; filter: blur(22px) brightness(0.5) saturate(1.25); opacity: 0; transition: opacity 0.3s ease; }
.glassy:hover .glass, .glassy:hover::after { opacity: 1; }
```
Setiap kartu hasil yang punya poster diberi lapisan `.glass`: poster yang sama, diperbesar lalu diburamkan. Lapisan ini tidak terlihat (`opacity: 0`) sampai kartunya disorot, lalu muncul pelan dalam 0,3 detik dan teks berganti terang. Jadi tiap film punya warna hover sendiri: *Gravity* biru angkasa, *Avatar* biru-oranye.

Detail tampilannya:
- `inset: -30px` membuat gambar lebih lebar dari kartu, jadi tepi blur yang pudar terpotong dan tidak terlihat
- blur menyembunyikan piksel yang pecah karena poster kecil diperbesar
- lapisan gelap 32% menjaga teks putih tetap terbaca, di poster terang sekalipun

**Label "Muat" yang jujur (K52), di `streamlit_app.py`:**
```python
left = more["total"] - len(shown) if more.get("total") is not None else None
label = "Muat lebih banyak" if left is None else f"Muat {min(PAGE_SIZE, left)} film lagi"
```
- `rank_movies` menyaring data, jadi totalnya diketahui (Tom Hanks 14 film, 10 tampil → "Muat 4 film lagi"). Kalau sisanya 0, tombolnya tidak muncul.
- Pencarian makna (`search_movies`) tidak punya total karena hasilnya selalu "film paling mirip berikutnya". Karena itu labelnya tidak menyebut angka.

**Logo di IG story (K53), di `app/story.py`:**
```python
alpha = Image.open(LOGO).getchannel("A").resize((size, size), Image.LANCZOS)
mark = Image.new("RGBA", (size, size), color)
mark.putalpha(alpha)
```
Kanal alfa menyimpan bentuk logo: piksel logo bernilai 255, latar dan lubang sproket bernilai 0. Bentuk itu dipasang ke kotak satu warna (warna teks tema). Hasilnya logo yang sama, tapi warnanya mengikuti tema, sehingga tetap terbaca di latar kuning Komedi maupun hitam Horor.

> 🎬 **Untuk video:** "Namanya Rakfilm. Tampilannya sengaja netral; warna datang dari poster filmnya, seperti Netflix atau Letterboxd. Tema terang dan gelap diatur di satu file config, logonya digambar dengan kode, dan semuanya memakai fitur resmi Streamlit, bukan CSS tempelan yang bisa rusak saat Streamlit di-update."

---

## 11. `scripts/eval.py`: set uji 14 pertanyaan (K60)

### Tugasnya
Menjalankan agent **sungguhan** (LLM, Qdrant, Langfuse) pada 10 pertanyaan yang mewakili tiap jenis kasus, memeriksa perilakunya secara otomatis, lalu menyimpan laporan di `notes/hasil-uji.md`. Dijalankan dengan `python -m scripts.eval`. Kode keluar 1 kalau ada yang gagal.

### Fungsi-fungsinya
| Bagian | Tugas |
|---|---|
| `run_turn()` | Satu giliran agent, memakai `stream_agent()` yang sama dengan app. Mengumpulkan tool yang dipanggil (nama, argumen, judul hasil, error), jawaban akhir, dan token |
| `Check` + fungsi pembuat (`called`, `arg_is`, `english_queries`, `answer_has`, `before`, ...) | Satu pemeriksaan = deskripsi + fungsi `(Result) -> bool`. Dibuat dari fungsi kecil supaya daftar kasus terbaca seperti kalimat |
| `GENERAL` | Tiga pemeriksaan untuk semua pertanyaan: jawaban tidak kosong, tidak ada error tool, tidak ditutup dengan pertanyaan |
| `CASES` | 10 pertanyaan, apa yang diuji, dan pemeriksaannya. Kasus 7 memakai `follows=6`, jadi riwayat percakapannya diambil dari kasus 6 |
| `write_report()` | Tabel ringkasan + rincian tiap pertanyaan (tool, hasil tiap pemeriksaan, potongan jawaban) |

### Baris penting
**Yang diperiksa adalah perilaku, bukan kata per kata:**
```python
Case("film christoper nolan", "typo nama sutradara",
     [called("rank_movies"), arg_contains("rank_movies", "director", "nolan"), answer_has("The Dark Knight", "Inception")])
```
Jawaban LLM berbeda sedikit tiap kali, jadi yang diperiksa: tool yang benar dipanggil, argumennya masuk akal, dan film kuncinya muncul.

**Pemeriksaan bahasa query (K26):**
```python
INDONESIAN_WORDS = {"yang", "dengan", "tentang", ...}  # di app/tools.py, dipakai juga oleh eval
not (set(re.findall(r"[a-z]+", q.lower())) & INDONESIAN_WORDS)
```
`&` pada `set` adalah irisan: kalau query memuat satu kata Indonesia saja, pemeriksaan gagal. Ini heuristik, bukan pendeteksi bahasa yang sempurna: query Indonesia yang tidak memuat satu pun kata di daftar akan lolos.

**Bukti bahwa uji bisa gagal:** pemeriksaan diuji dengan hasil palsu yang meniru kegagalan di uji manual (query Indonesia, klaim adegan, penutup berupa pertanyaan, tanpa tool, salah tool). Semuanya terdeteksi.

### Hasil
Putaran pertama (prompt v7): 10/10, 9/10, 9/10. Yang gagal: pertanyaan #10 (rendang), karena agent menutup penolakannya dengan "Ada hal lain tentang film yang bisa saya bantu?" (aturan 6). Perbaikan: prompt v8 (aturan 8) untuk penolakan, dan penolakan query non-Inggris langsung di `search_movies` (K61): kalau query memuat kata Indonesia, tool mengembalikan `{"error": "... translate ..."}` dan agent mengulang dengan query Inggris. Setelah itu tiga putaran berturut-turut 10/10 (58/58 pemeriksaan).

### Pertanyaan yang mungkin ditanyakan
**T: Kenapa hasilnya bisa berbeda antar putaran?**
J: LLM tidak deterministik: pertanyaan yang sama bisa menghasilkan kalimat berbeda. Karena itu pemeriksaan melihat perilaku, dan satu pertanyaan yang sesekali gagal adalah temuan yang berguna (di sini: aturan "jangan menutup dengan pertanyaan" tidak dipatuhi model untuk penolakan).

**T: Apakah uji ini memakai uang?**
J: Ya, tapi kecil: satu putaran sekitar 30 ribu token (kurang dari satu sen). Trace-nya juga tercatat di Langfuse dengan `session_id` berawalan `eval-`, jadi mudah dipisahkan dari pemakaian asli.

> 🎬 **Untuk video:** "Saya tidak hanya mencoba app dengan tangan. Ada set uji 10 pertanyaan yang dijalankan otomatis: tiap pertanyaan memeriksa tool yang dipanggil, bahasa query, dan film kunci di jawaban. Pernah satu pertanyaan sering gagal, dan itu menunjukkan model tidak patuh pada satu aturan di prompt. Ini laporannya."

### Dua bahasa dan penjagaan tool (K65, K66)
Tiga aturan di prompt (query berbahasa Inggris, jujur soal adegan, bahasa jawaban) ternyata sering diabaikan `gpt-4.1-mini`. Setiap kali, pemecahannya sama: **tegakkan di kode, jangan hanya di prompt.**

| Aturan | Penegakan di kode |
|---|---|
| Query `search_movies` harus Inggris (K61) | `search_movies` menolak query yang memuat kata Indonesia, agent mengulang |
| Jujur soal adegan atau kutipan (K59) | parameter `describes_scene` + `note` di hasil tool |
| Bahasa jawaban = bahasa pertanyaan (K65) | `reply_language()` di `agent.py` menambah "(Reply in English.)" di pesan untuk agent |
| Nama orang tidak boleh di kolom `title` (K66) | `_ranked()` mengabaikan `title` yang tidak cocok kalau ada `director` atau `star` |
| `genre=''` tidak boleh membuat tool galat (K81) | `OptionalGenre`: string kosong diubah jadi `None` sebelum validasi, jadi sama dengan tanpa genre; daftar 21 genre di skema tetap |
| Nama orang di peran yang benar (K80) | `_fix_role()`: kalau nama dikirim sebagai `star` tapi di seluruh dataset hanya pernah jadi sutradara, dicari sebagai `director` (dan sebaliknya). Hasil tool membawa `role_fixed` + `note` supaya agent menjawab "disutradarai", dan panel menampilkan "Peran dibetulkan tool" |

```python
english = sum(w in ENGLISH_MARKERS for w in words); indonesian = sum(w in INDONESIAN_MARKERS for w in words)
return "English" if english > indonesian else "Indonesian"
```
Bahasa dideteksi dengan menghitung kata penanda, tanpa panggilan API. Hasil seri (termasuk pertanyaan satu kata seperti "Inception") dianggap Indonesia.

> 🎬 **Untuk video:** "Saya menemukan model sering mengabaikan aturan di prompt, jadi saya memindahkan aturan penting ke kode: tool menolak query yang bukan Inggris, tool menandai pertanyaan adegan, dan kode memastikan bahasa jawaban sesuai pertanyaan. Set uji 14 pertanyaan membuktikannya, tiga putaran berturut-turut lolos semua."

---

## 12. Data orang film: `fetch_people.py` dan `translate_people.py` (K69, K70)

### Tugasnya
Dataset hanya memuat nama sutradara dan pemain. Dua skrip offline menambah bio dan foto dari Wikipedia lalu menerjemahkan bionya, hasilnya `data/people.csv` (3.202 baris). App hanya membaca file itu, jadi tanpa jaringan dan tanpa kunci baru saat berjalan.

### Fungsi-fungsinya
| Fungsi | Tugas |
|---|---|
| `fetch_json(url)` | Ambil JSON. 404 = None ("memang tidak ada"). 429 dan 5xx ditunggu lalu diulang (`Retry-After`, jeda 1, 2, 4... detik). Kalau tetap gagal, lempar error |
| `find_page(name)` | Coba judul persis, lalu variasi "(actor)", "(actress)", "(director)", lalu pencarian judul sebagai cadangan |
| `same_name(a, b)` | Dua nama dianggap orang yang sama kalau tiap kata hampir identik (≥88%, urutan bebas) |
| `is_person(page)` | Artikel biasa dengan deskripsi profesi orang film (actor, director, entertainer, dan lain-lain) |
| `lookup(name)` | Satu baris `people.csv`, atau None kalau gagal sementara (tidak disimpan) |
| `subject_named(row, text)` | (translate) Terjemahan harus menyebut nama belakang orangnya, atau nama dari kalimat pembuka bio aslinya |
| `estimate_cost(texts)` | (translate) Perkiraan biaya sebelum memanggil LLM |

### Baris penting
**404 tidak sama dengan gagal:**
```python
except urllib.error.HTTPError as error:
    if error.code == 404: return None
    wait = float(error.headers.get("Retry-After") or 0) if error.code == 429 else 0
    time.sleep(max(wait, 2 ** attempt))
```
Percobaan pertama mencatat semua error HTTP sebagai "tidak ketemu" dan hanya 28% bio yang terkumpul. Sekarang hanya 404 yang berarti "tidak ada".

**Mencegah salah orang, per kata:**
```python
words_a, words_b = (sorted(re.sub(r"[yj]", "i", w) for w in plain(n).split()) for n in (a, b))
return len(words_a) == len(words_b) and all(SequenceMatcher(None, x, y).ratio() >= 0.88 for x, y in zip(words_a, words_b))
```
Kemiripan huruf seluruh nama tidak bisa membedakan "Michelle La/Law" (96%, orang berbeda) dari "Anatoliy/Anatoly" (97%, orang sama). Per kata: "La" vs "Law" hanya 80% sehingga ditolak. `sorted` membuat urutan bebas ("Kar-Wai Wong" = "Wong Kar-wai"), dan y dan j disamakan dengan i untuk transliterasi Rusia dan Turki.

**Pengaman biaya terjemahan:**
```python
if cost > MAX_COST_USD: raise SystemExit("Perkiraan melewati batas, tidak ada yang dikirim.")
```
Perkiraan $0,63, batas $0,83 (±Rp15.000), sebenarnya ±$0,55.

**Deteksi hasil model yang tertukar:** model melewatkan dua bio dalam satu kelompok dan jawabannya bergeser ke baris tetangga. `subject_named` memeriksa bahwa terjemahan menyebut orangnya. Yang gagal dibuang dan diulang.

### Pertanyaan yang mungkin ditanyakan
**T: Kenapa data diambil offline, bukan saat pengguna membuka?**
J: Tanpa jaringan saat berjalan, tidak ada yang bisa gagal karena Wikipedia sedang lambat, tidak ada tambahan waktu tunggu, dan tidak ada kunci baru di app publik. Pengambilan sekali jalan ±8 menit.

**T: Kenapa tidak TMDB?**
J: Cakupan Wikipedia sudah 100% untuk orang yang muncul di 3 film atau lebih dan ±97% untuk sutradara. Yang kosong hanya pemain kecil. TMDB butuh akun dan kunci baru dan syarat atribusi tambahan.

**T: Bagaimana kamu tahu datanya benar?**
J: Tiga pemeriksaan: audit pasangan nama-judul yang berbeda (87 baris dibaca satu per satu), pembuangan pencocokan salah orang, dan pemeriksaan bahwa terjemahan menyebut orangnya.

> 🎬 **Untuk video:** "Dataset tidak punya bio atau foto, jadi saya mengambilnya dari Wikipedia sekali secara offline. Percobaan pertama hanya menemukan 28% karena pembatasan kecepatan saya catat sebagai 'tidak ada'. Itu saya perbaiki. Lalu pencocokan nama menukar beberapa orang, jadi saya ganti dengan pembandingan kata per kata dan memeriksa hasilnya satu per satu. Hasil akhirnya bio untuk 92,6% orang, dan 100% untuk yang muncul di tiga film atau lebih."

---

## 13. `get_person_info` dan panel orang (K71)

### Tugasnya
Menjawab "siapa Christopher Nolan?" dari data, dan membuka panel orang (foto, bio, angka, film) saat nama sutradara atau pemain diklik. Keduanya memakai satu fungsi data yang sama, `person_profile()`, jadi tidak ada angka yang bisa berbeda antara jawaban agent dan panel.

### Fungsi-fungsinya
| Fungsi | Tugas |
|---|---|
| `load_people()` (`data.py`) | Baca `people.csv` sekali, diindeks nama seperti di dataset |
| `_filmography()` | `{nama: [(id film, peran)]}` untuk semua orang, dihitung sekali dari 1.000 film |
| `person_profile(name)` | Bio, foto, peran, rata-rata rating, rentang tahun, dan film terurut rating |
| `find_person(query)` (`tools.py`) | Cari nama dalam 3 lapis: persis, semua kata ada (urutan bebas), lalu typo |
| `get_person_info` | Tool kelima: hasilnya bio Inggris, angka dari dataset, dan 10 film teratas |
| `person_hero` (`movie_cards.py`) | Komponen bagian atas panel: latar foto buram, foto di atas, inisial kalau tanpa foto |
| `person_dialog` (`streamlit_app.py`) | Panel: hero, tombol "Teks asli", tautan sumber, "Tanya Rakfilm", grid film |

### Baris penting
**Nama dataset dan judul Wikipedia sama-sama jadi alias:**
```python
index[normalize(name)] = name                      # "kar wai wong" -> "Kar-Wai Wong"
index.setdefault(normalize(row["title"]), name)    # "wong kar wai" -> "Kar-Wai Wong"
```
Dataset menulis "Kar-Wai Wong", Wikipedia "Wong Kar-wai". Keduanya menunjuk orang yang sama, jadi pengguna menemukannya dengan ejaan mana pun. `setdefault` membuat nama dataset menang kalau dua kunci bertabrakan.

**Urutan kata bebas, tanpa mencocokkan huruf per huruf:**
```python
partial = {name for key, name in index.items() if words <= set(key.split())}
```
`<=` pada `set` berarti "himpunan bagian": semua kata query ada di nama. "hanks" menemukan "Tom Hanks", "nolan" menemukan "Christopher Nolan". Hasil diurutkan menurut jumlah film (yang muncul di lebih banyak film dulu).

**Tool yang meneruskan judul film ke pencarian film:**
```python
as_movie = json.loads(get_movie_details.invoke({"titles": [name]}))
if as_movie["movies"]: return json.dumps(as_movie | {"note": "... a movie title, not a person ..."})
```
"siapa sutradara Parasite?" sering dikirim model ke tool orang seolah "Parasite" nama orang, dan petunjuk di hasil tool tidak dipatuhi. Maka kalau nama tidak ketemu sebagai orang, tool orang sendiri mencari film itu dan mengembalikan detailnya (sutradara dan pemain), apa pun tool yang dipilih model. Ini pola yang sama dengan K59 dan K61: aturan penting ditegakkan di kode.

**Penyalur satu panel per rerun:**
```python
if (opened_movie := st.session_state.pop("open_movie", None)) is not None: movie_dialog(opened_movie)
elif opened_person := st.session_state.pop("open_person", None): person_dialog(opened_person)
```
Panel orang dibuka lewat `open_person` yang dititipkan tombol nama, dan poster di panel orang membuka panel film lewat `open_movie`. `pop` membuang nilainya setelah dipakai, jadi panel tidak muncul lagi di rerun berikutnya.

### Pertanyaan yang mungkin ditanyakan
**T: Kenapa klik nama tidak lagi bertanya ke agent seperti dulu (K43)?**
J: Panel orang menampilkan filmnya langsung dari data, tanpa panggilan LLM, jadi lebih cepat dan tanpa biaya token. Pengguna yang ingin penjelasan tetap bisa menekan "Tanya Rakfilm tentang …".

**T: Dari mana bio dan fotonya?**
J: Wikipedia, diambil sekali secara offline (bagian 12). Setiap panel menyebut sumbernya (CC BY-SA 4.0).

**T: Bagaimana kalau orangnya tidak ada di dataset?**
J: Tool mengembalikan "tidak ketemu" dan petunjuk untuk tidak menjelaskan orang itu dari ingatan model. Uji "siapa Gal Gadot?" menjawab jujur.

> 🎬 **Untuk video:** "Dataset hanya punya nama. Saya menambah tool kelima, get_person_info, yang menjawab dari bio Wikipedia yang saya ambil offline, plus panel orang di UI. Saya menemukan model salah mengirim judul film ke tool ini, jadi tool-nya sendiri meneruskan ke pencarian film. Hasilnya benar walau model memilih tool yang salah."


## 14. `trim_offer`: memotong tawaran penutup (K74)

**Masalahnya.** Prompt melarang jawaban ditutup dengan tawaran ("Jika Anda ingin, saya bisa..."), tapi model kadang tetap menulisnya. Aturan di prompt hanya permintaan; aturan di kode pasti.

**Kodenya** (`app/agent.py`):
1. `OFFER` adalah satu regex berisi pembuka kalimat tawaran dalam bahasa Indonesia dan Inggris.
2. `trim_offer(answer)` memecah jawaban per **baris**, lalu baris terakhir jadi kalimat (dipecah di spasi setelah `.`, `!`, atau `?`, tidak pernah di baris baru). Selama kalimat **terakhir** cocok `OFFER`, kalimat itu dibuang. Kalau seluruh baris terakhir habis, baris itu dibuang dan baris sebelumnya diperiksa. Berhenti begitu ketemu kalimat biasa.
3. Kalau seluruh jawaban ternyata tawaran, jawaban dikembalikan apa adanya (tidak pernah kosong).
4. Hasilnya selalu **awalan** teks asli: fungsi ini hanya memotong ekor, tidak pernah mengubah susunan baris di atasnya.

**Bug yang diperbaiki (7 Nov, K77).** Versi pertama memecah kalimat dengan `\s+`, yang juga cocok dengan baris baru, lalu menyambungnya kembali dengan spasi. Akibatnya, kalau paragraf terakhir berupa daftar yang barisnya diakhiri titik, semua film tergabung jadi satu paragraf, dan kartu film berubah jadi grid poster. Ketahuan dari tangkapan layar Reiner. Diuji ulang pada 190 jawaban asli dari Langfuse: versi lama merusak 38 jawaban (±20%), versi baru 0, dan tidak ada tawaran yang lolos.

**Dipakai di** `streamlit_app.py`, tepat setelah `st.write_stream` selesai dan sebelum `show_answer` dan penyimpanan ke riwayat.

### Pertanyaan yang mungkin ditanyakan
**T: Kenapa tidak diperbaiki di prompt saja?**
J: Sudah dicoba dua kali (v5 dan v8). Model ini sering mengabaikan aturan panjang. Aturan yang dipakai berulang di proyek ini: yang penting ditegakkan di kode, lalu diuji.

**T: Apakah bisa salah memotong?**
J: Hanya kalimat paling akhir yang cocok pola tawaran. Pertanyaan klarifikasi ("film mana yang kamu maksud?") dan kalimat di tengah tidak disentuh. Ada 11 kasus uji untuk batas ini, ditambah uji ulang pada 190 jawaban asli.

> 🎬 **Untuk video:** "Di screenshot saya sendiri jawaban ditutup tawaran, padahal prompt melarang. Daripada menambah aturan di prompt, saya potong di kode dengan satu fungsi kecil."


## 15. Arsitektur supervisor: 1 supervisor + 2 sub-agent (K75)

**Definisi dulu.** Agent = LLM + prompt + tool. LLM tanpa tool hanya chatbot.

**Sekarang ada 3 agent:**

| Agent | Tool | Tugas |
|---|---|---|
| `supervisor` | tombol oper (`transfer_to_rag_agent`, `transfer_to_data_agent`) + `forward_message` | memilih sub-agent |
| `rag_agent` (sub-agent) | `search_movies`, `similar_movies` | cari film dari cerita, film mirip |
| `data_agent` (sub-agent) | `get_movie_details`, `rank_movies`, `get_person_info` | fakta, peringkat, profil orang |

Pengguna hanya bicara dengan supervisor. Sub-agent bekerja di belakang layar.

**Alur "5 film horor terbaik":**
```
User → supervisor: "soal peringkat" → transfer_to_data_agent
     → data_agent: rank_movies(genre="Horror") → menulis jawaban → kembali ke supervisor
     → supervisor: forward_message("data_agent") → jawaban data_agent sampai ke user apa adanya
```
"Cara masak rendang": supervisor tidak mengoper, langsung menjawab "Saya hanya membantu soal film."

**Kodenya** (`app/agent.py`):
1. `_build_agent(prompt_version, supervisor_version)`: di-cache per **pasangan versi prompt** (`@lru_cache`). Mengambil kedua prompt dengan versi itu, lalu membuat dua `create_agent(..., name="rag_agent" / "data_agent")` dengan tool masing-masing dan prompt `movie-agent-system`, dan `create_supervisor([rag_agent, data_agent], prompt=..., tools=[forward_message], output_mode="full_history")`. Nama sub-agent otomatis jadi tool oper `transfer_to_<nama>`. `output_mode="full_history"` menyimpan semua pesan sub-agent (termasuk tool call) di riwayat, supaya panel tool call dan kartu film tetap terisi.
   - **Tautan prompt per agent (K78).** Setiap sub-agent diberi `.with_config(_linked(prompt))`, yaitu metadata `langfuse_prompt`. Prompt supervisor dibuat sebagai `RunnableLambda` yang menghasilkan pesan yang sama dengan teks biasa (`SystemMessage` + riwayat), supaya bisa membawa `_linked(supervisor_prompt)`. Hasilnya di Langfuse: generation supervisor tertaut ke `movie-supervisor-system`, generation sub-agent ke `movie-agent-system`.
2. `get_agent()`: ambil dua prompt berlabel `production` dari Langfuse (`movie-agent-system`, `movie-supervisor-system`), lalu panggil `_build_agent` dengan nomor versinya. Kembalikan supervisor + kedua objek prompt. Metadata run di `stream_agent` sengaja **tidak** membawa `langfuse_prompt`: metadata run menimpa metadata tiap agent, sehingga semua generation akan tertaut ke satu prompt.
3. `stream_agent(...)`: `agent.stream(..., stream_mode=["messages", "values"], subgraphs=True)`.
   - `subgraphs=True` membuat setiap potongan token membawa `namespace`, yaitu asal token: `("rag_agent:…",)`, `("data_agent:…",)`, atau `("supervisor:…",)`.
   - Yang dialirkan ke layar: token sub-agent. Token supervisor hanya kalau belum ada sub-agent yang bicara (di luar topik). Kalau supervisor tetap menyalin jawaban sub-agent, salinan itu tidak ditampilkan.
   - `values` di tingkat atas = state penuh; pesan baru = `history[len(messages):]`.

**Di `streamlit_app.py` dan `scripts/eval.py`:** tool call yang namanya diawali `transfer_` disaring, karena itu tombol oper supervisor, bukan tool film.

### Pertanyaan yang mungkin ditanyakan
**T: Kenapa supervisor, bukan swarm?**
J: Pertanyaan film hampir selalu jatuh ke satu bidang, jadi cukup satu pengatur yang memilih. Swarm cocok kalau agent harus saling mengoper di tengah percakapan, dan perlu mengingat agent mana yang aktif antar giliran. Memori kita hanya riwayat chat.

**T: Kenapa 2 sub-agent, bukan 5 (satu per tool)?**
J: Satu sub-agent per tool hanya menambah panggilan LLM tanpa menambah kemampuan. Pembagian RAG vs data mengikuti dua jenis sumber: Qdrant (vektor) dan CSV (data terstruktur).

**T: Apa harganya dibanding agent tunggal?**
J: Set uji 17 pertanyaan tetap lolos semua. Rata-rata 6,9 dtk vs 4,3 dtk per pertanyaan, biaya ±10% lebih mahal, karena supervisor harus memutuskan dulu.

**T: Apa itu `forward_message`?**
J: Tool bawaan `langgraph-supervisor`. Supervisor meneruskan jawaban sub-agent tanpa menulis ulang, sehingga tidak ada detail yang hilang dan tidak ada token terbuang. Karena model kadang tetap menulis ulang, layar dijaga di kode: yang tampil selalu jawaban sub-agent.

**T: Kenapa prompt `rag_agent` menyebut `rank_movies`, padahal ia tidak memegangnya? (K76)**
J: Kedua sub-agent memakai satu prompt bersama (v8). Saya sudah mencoba versi tanpa daftar tool (v9), dua kali: hasilnya turun ke 15/17, karena `data_agent` memakai `get_person_info` untuk menghitung film Miyazaki dan salah hitung. Daftar tool itu yang membantu model memilih tool yang tepat, jadi saya kembali ke v8. Sub-agent tetap hanya bisa memanggil tool miliknya sendiri.

**T: Kenapa namanya `movie-agent-system`, padahal disebut "prompt sub-agent"? (K76)**
J: Itu satu prompt yang sama. `movie-agent-system` adalah nama teknisnya di Langfuse dan kode, dibuat 22 Okt waktu sistem masih agent tunggal. "Prompt sub-agent" adalah sebutan perannya sekarang. Saya tidak mengganti nama karena di Langfuse nama adalah identitas prompt: nama baru berarti mulai lagi dari v1, dan riwayat v1–v8 beserta metrik dan skor 👍/👎-nya tertinggal di prompt lama.

**T: Di tab Graph Langfuse, kenapa `supervisor` ada di bawah? Apa urutannya salah?**
J: Urutannya benar; lihat tab Tree atau Timeline: supervisor → `transfer_to_data_agent` → `data_agent` → `rank_movies` → kembali ke supervisor. Tab Graph menggabungkan kotak dari tiga graf sekaligus: graf utama (`supervisor`, `data_agent`), graf di dalam supervisor (`agent` adalah LLM supervisor, `tools` menjalankan tombol oper), dan graf di dalam sub-agent (`model` adalah LLM sub-agent, `tools` menjalankan tool film). Nomor langkah mulai lagi dari 1 di tiap graf, jadi letak kotaknya tidak menunjukkan urutan kerja.

**T: Panel menulis "Judul tidak cocok: Spirited Away". Apa filmnya tidak ada?**
J: Ada, dengan judul aslinya, *Sen to Chihiro no kamikakushi* (2001). Dataset menulis film non-Inggris dengan judul asli, jadi pencarian judul "Spirited Away" gagal. Tool lalu memberi petunjuk, dan agent mencoba lagi dengan judul asli dan berhasil. Panel memperlihatkan kedua percobaan itu apa adanya (K32, K79).

**T: Kenapa `similar_movies` tidak memakai reranker?**
J: Reranker menilai seberapa cocok sebuah dokumen dengan sebuah **pertanyaan**. "Film mirip X" tidak punya pertanyaan, yang ada film X itu sendiri, dan kemiripan antar-sinopsis sudah diukur oleh vektor film X yang dipakai langsung sebagai query (K34). Reranker tetap dipakai di `search_movies`, dan skornya tampil di panel (K58).

**T: Untuk "film tentang orang masuk mimpi", kenapa Inception tidak di urutan pertama?**
J: Reranker menilai kecocokan kata secara harfiah. Sinopsis Inception di dataset menulis "dream-sharing technology", bukan "masuk ke mimpi", jadi skornya 0,08, sedangkan Paprika ("masuk ke mimpi pasien") 0,65. Inception tetap masuk 5 besar dan disebut di jawaban. Untuk pertanyaan yang lebih spesifik, "pencuri yang masuk ke mimpi orang", Inception di urutan 1 dengan skor 0,85. Reranker juga membantu di kasus yang sama: Requiem for a Dream, yang bukan film tentang mimpi, didorong ke bawah (0,01).

**T: Apakah supervisor benar-benar meneruskan jawaban dengan `forward_message`?**
J: Hanya 1 dari 4 kali (36 dari 145 trace); sisanya ia menulis ulang. Karena itu layar tidak bergantung padanya: `stream_agent` hanya menampilkan jawaban sub-agent. Harganya ±85 token dan ±0,6 detik per tulisan ulang.

**T: Kenapa data terstruktur tidak disimpan di SQLite, dengan agent menulis SQL sendiri (text-to-SQL)? (K77)**
J: Saya menimbangnya. Ada celah nyata: "genre apa yang rating rata-ratanya paling tinggi?" dijawab Drama, padahal yang benar War, karena `rank_movies` hanya menghitung satu kelompok per panggilan dan agent membandingkan 2 dari 21 genre saja. Text-to-SQL bisa menjawabnya dengan satu query, tapi perlu pagar pengaman (koneksi read-only, hanya `SELECT`, batas baris dan waktu) dan uji ulang tiga putaran. Totalnya 2–3 jam, tiga hari sebelum deadline. Jadi saya memilih mencatatnya sebagai keterbatasan, bukan menambah risiko regresi.

> 🎬 **Untuk video:** "Sistem ini punya 3 agent: supervisor yang mengatur, dan 2 sub-agent yang mengerjakan. rag_agent mencari di Qdrant, data_agent membaca data terstruktur. Saya uji dengan 17 pertanyaan yang sama seperti agent tunggal: semuanya lolos, dengan biaya ±10% lebih mahal."

## 16. `server.py`: Rakfilm sebagai REST API untuk Cloud Run (K82)

### Tugasnya
Membuka agent yang sama dengan app Streamlit lewat HTTP, supaya bisa dipakai aplikasi lain (web, mobile, bot) dan dijalankan di Docker / Google Cloud Run. Tidak ada logika agent baru: `server.py` hanya "pintu" lain ke `app/agent.py`.

### Alurnya (sama dengan `streamlit_app.py`)
1. `start_run`: pesan terakhir harus dari user (422 kalau bukan) → cek kuota `quota.blocked` (429 kalau habis) → catat `quota.record`.
2. `stream_agent(messages, session_id, run)`: supervisor memilih sub-agent, jawaban mengalir potong demi potong, `run` terisi pesan baru + `trace_id`.
3. `result`: `get_client().flush()` mengirim trace ke Langfuse sekarang juga, `trim_offer` memotong tawaran penutup, `summarize` mengambil rute dan tool call.

### Baris penting
- `def chat(...)`, bukan `async def`: `stream_agent` bersifat sinkron (menunggu OpenRouter), jadi FastAPI menjalankannya di thread terpisah dan server tetap bisa melayani permintaan lain.
- `/chat/stream` mengirim **Server-Sent Events**: `event: token` berkali-kali, lalu satu `event: done` berisi jawaban bersih. Kuota dicek **sebelum** stream dimulai, karena setelah stream jalan kode status 200 sudah terkirim dan tidak bisa diganti 429.
- `lifespan`: CSV film dan orang dimuat saat server start (pertanyaan pertama tidak menunggu), `shutdown()` Langfuse saat berhenti.
- `check_api_key`: hanya aktif kalau env `API_KEY` diisi; `secrets.compare_digest` membandingkan tanpa membocorkan panjang kecocokan lewat waktu.

### Pertanyaan yang mungkin ditanyakan

**T: Kenapa server tidak menyimpan riwayat chat?**
J: Supaya server *stateless*: Cloud Run bisa mematikan atau mengganti instance kapan saja tanpa kehilangan percakapan. Klien mengirim seluruh riwayat setiap kali, persis seperti `st.session_state.chat` dikirim ke agent di Streamlit (K07).

**T: Kenapa `flush()` dipanggil di setiap jawaban?**
J: SDK Langfuse mengirim trace di latar belakang. Di Cloud Run, CPU diperlambat begitu respons selesai, jadi kiriman latar bisa tertahan atau hilang. `flush()` sebelum respons ditutup memastikan trace sampai, dengan biaya beberapa ratus milidetik.

**T: Kenapa `--max-instances 1`?**
J: Penghitung kuota (K68) hidup di memori proses. Dengan dua instance, batas 150 pertanyaan per jam menjadi 300. Untuk demo, satu instance dengan banyak permintaan bersamaan sudah cukup.

**T: Kenapa ada `requirements-server.txt` terpisah?**
J: Server tidak memakai Streamlit dan Pillow. Tanpa keduanya image lebih kecil dan build lebih cepat. Versi paket lain sama persis dengan `requirements.txt`, jadi perilaku agent tidak berubah.

**T: Kenapa harus Docker, bukan langsung `pip install` di server?**
J: Supaya lingkungan yang diuji sama persis dengan yang berjalan. `Dockerfile` mengunci sistem operasi (Debian slim), Python 3.12, dan 75 paket dari `requirements-server.lock`. Image dibangun dan diuji di Mac (`deploy_gcp.sh build`, `run`, `test`), lalu image yang **sama** di-push dan dijalankan Cloud Run. Tidak ada lagi "di laptop jalan, di server error".

**T: Apa bedanya `requirements-server.txt` dan `requirements-server.lock`?**
J: `.txt` berisi 10 paket yang dipakai langsung oleh kode; inilah yang diubah manusia. `.lock` berisi seluruh 75 paket, termasuk turunannya, dengan versi pasti, dan dibuat oleh mesin (`deploy_gcp.sh lock`). Tanpa `.lock`, build bulan depan bisa mengambil versi turunan yang lebih baru. Saat dicek, 12 paket sudah melenceng, misalnya `langchain-core` 1.7.6 → 1.8.1. File kunci dibuat dengan batasan versi dari `.venv` yang sudah lolos eval 17/17.

**T: Kenapa build memakai `--platform linux/amd64`?**
J: Mac ini memakai chip Apple (ARM), sedangkan Cloud Run memakai Linux x86. Image ARM akan gagal start di Cloud Run (`exec format error`). Rosetta di Docker Desktop membuat build x86 di Mac tetap cepat.

