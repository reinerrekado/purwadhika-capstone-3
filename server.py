"""Rakfilm sebagai REST API (FastAPI), siap dijalankan di Docker / Google Cloud Run (K82).

Memakai agent yang sama persis dengan streamlit_app.py: supervisor + rag_agent + data_agent dari app/agent.py,
pembatas pemakaian dari app/quota.py, trace dan feedback ke Langfuse. Server tidak menyimpan riwayat chat: klien
mengirim seluruh riwayat tiap kali bertanya (sama seperti Streamlit, K07).

Endpoint:
    GET  /health        cek hidup untuk Cloud Run (tanpa memanggil layanan luar)
    POST /chat          jawaban utuh dalam satu JSON
    POST /chat/stream   jawaban mengalir (Server-Sent Events): event token, lalu done atau error
    POST /feedback      jempol 👍/👎 jadi score `user_feedback` di trace Langfuse (K36)
    GET  /docs          dokumentasi interaktif (Swagger) bawaan FastAPI

Jalankan lokal:  uvicorn server:app --reload --port 8080
"""

import json
import logging
import os
import secrets
from collections import Counter
from collections.abc import Iterator
from contextlib import asynccontextmanager
from typing import Literal
from uuid import uuid4

from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse
from langfuse import get_client
from pydantic import BaseModel, Field

from app import quota
from app.agent import send_feedback, stream_agent, trim_offer
from app.data import load_movies, load_people

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
logger = logging.getLogger("rakfilm.server")

ERROR_MESSAGE = ("Maaf, Rakfilm sedang tidak bisa menjawab. Layanan di belakangnya mungkin sedang sibuk atau "
                 "kuota demo habis. Coba kirim ulang pertanyaanmu sebentar lagi.")  # sama dengan Streamlit (K72)
API_KEY = os.getenv("API_KEY")  # opsional: kalau diisi, setiap permintaan wajib membawa header X-API-Key
_asked: Counter[str] = Counter()  # pertanyaan per session_id, pengganti st.session_state.asked (K68)


@asynccontextmanager
async def lifespan(_: FastAPI):
    """Muat CSV film dan orang sekali saat start supaya pertanyaan pertama tidak menunggu; kirim sisa trace saat berhenti."""
    load_movies(), load_people()
    yield
    get_client().shutdown()  # Cloud Run mengirim SIGTERM sebelum mematikan instance


app = FastAPI(title="Rakfilm API", version="1.0.0", lifespan=lifespan,
              description="Asisten film agentic RAG di atas IMDB Top 1000: supervisor + rag_agent + data_agent.")
app.add_middleware(CORSMiddleware, allow_methods=["GET", "POST"], allow_headers=["*"],
                   allow_origins=[o.strip() for o in os.getenv("ALLOWED_ORIGINS", "*").split(",")])


def check_api_key(x_api_key: str | None = Header(default=None)) -> None:
    """Tolak permintaan tanpa X-API-Key yang benar, tapi hanya kalau env API_KEY diisi."""
    if API_KEY and not secrets.compare_digest(x_api_key or "", API_KEY):
        raise HTTPException(status_code=401, detail="X-API-Key tidak valid.")


class Message(BaseModel):
    role: Literal["user", "assistant"]
    content: str = Field(min_length=1, max_length=4000)


class ChatRequest(BaseModel):
    messages: list[Message] = Field(min_length=1, max_length=50, description="Seluruh riwayat; pesan terakhir = pertanyaan baru")
    session_id: str | None = Field(default=None, max_length=64, description="Kosongkan untuk percakapan baru")


class ToolCall(BaseModel):
    agent: str
    name: str
    args: dict


class ChatResponse(BaseModel):
    answer: str
    session_id: str
    trace_id: str | None
    route: list[str]
    tool_calls: list[ToolCall]


class FeedbackRequest(BaseModel):
    trace_id: str = Field(min_length=1, max_length=64)
    thumbs_up: bool


def start_run(request: ChatRequest) -> tuple[list[dict], str]:
    """Validasi giliran, cek kuota, lalu catat pertanyaan. Urutannya sama dengan streamlit_app.py."""
    if request.messages[-1].role != "user":
        raise HTTPException(status_code=422, detail="Pesan terakhir harus dari user.")
    session_id = request.session_id or uuid4().hex  # satu percakapan = satu session Langfuse
    if limit_message := quota.blocked(_asked[session_id]):
        raise HTTPException(status_code=429, detail=limit_message)
    _asked[session_id] += 1
    quota.record()
    return [m.model_dump() for m in request.messages], session_id


def summarize(new_messages: list) -> dict:
    """Rute supervisor dan tool call film per sub-agent; versi ringkas summarize_run di streamlit_app.py (K79)."""
    route, agent, tool_calls = [], "supervisor", []
    for message in new_messages:
        for call in getattr(message, "tool_calls", None) or []:
            if call["name"].startswith("transfer_to_"):
                agent = call["name"].removeprefix("transfer_to_")
                route.append(agent)
            elif call["name"].startswith("transfer_back_"):
                agent = "supervisor"
            elif call["name"] != "forward_message":
                tool_calls.append({"agent": agent, "name": call["name"], "args": call["args"]})
    return {"route": route, "tool_calls": tool_calls}


def result(answer: str, session_id: str, run: dict) -> dict:
    """Jawaban akhir: tawaran penutup dipotong (K74), trace dikirim sebelum respons selesai."""
    get_client().flush()  # Cloud Run memperlambat CPU setelah respons, jadi trace dikirim sekarang
    return {"answer": trim_offer(answer), "session_id": session_id, "trace_id": run.get("trace_id"),
            **summarize(run.get("messages", []))}


@app.get("/health", tags=["ops"])
def health() -> dict:
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse, tags=["chat"], dependencies=[Depends(check_api_key)])
def chat(request: ChatRequest) -> dict:
    """Satu pertanyaan, satu jawaban utuh. Fungsi biasa (bukan async): FastAPI menjalankannya di thread terpisah."""
    messages, session_id = start_run(request)
    run: dict = {}
    try:
        answer = "".join(stream_agent(messages, session_id, run))
    except Exception:  # OpenRouter, Qdrant, atau Langfuse gagal (K72)
        logger.exception("Agent gagal menjawab")
        raise HTTPException(status_code=503, detail=ERROR_MESSAGE)
    return result(answer, session_id, run)


def sse(event: str, data: dict) -> str:
    return f"event: {event}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"


@app.post("/chat/stream", tags=["chat"], dependencies=[Depends(check_api_key)])
def chat_stream(request: ChatRequest) -> StreamingResponse:
    """Jawaban mengalir sebagai Server-Sent Events.

    `token` berisi potongan teks; `done` berisi jawaban bersih (pakai ini untuk menggantikan teks yang mengalir,
    karena tawaran penutup baru dipotong di akhir) beserta trace_id, rute, dan tool call; `error` kalau agent gagal.
    """
    messages, session_id = start_run(request)  # kuota dicek sebelum stream, jadi penolakan tetap HTTP 429

    def events() -> Iterator[str]:
        run: dict = {}
        parts = []
        try:
            for text in stream_agent(messages, session_id, run):
                parts.append(text)
                yield sse("token", {"text": text})
            yield sse("done", result("".join(parts), session_id, run))
        except Exception:
            logger.exception("Agent gagal menjawab (stream)")
            yield sse("error", {"detail": ERROR_MESSAGE})

    return StreamingResponse(events(), media_type="text/event-stream",
                             headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})


@app.post("/feedback", status_code=204, tags=["chat"], dependencies=[Depends(check_api_key)])
def feedback(request: FeedbackRequest) -> None:
    """Kirim ulang dengan trace_id yang sama untuk mengganti jempol (score_id tetap, K36)."""
    send_feedback(request.trace_id, request.thumbs_up)
    get_client().flush()
