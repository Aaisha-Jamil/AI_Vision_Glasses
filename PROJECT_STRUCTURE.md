# AI Vision Notes: Project Structure & Code Guide

This is a map of the repository: what each folder and file does, how the parts talk to each other, and where to look when you need to change something.

- For setup and running instructions, see [README.md](README.md).
- For what has changed recently and what is still open, see [PROGRESS_AND_IMPROVEMENTS.md](PROGRESS_AND_IMPROVEMENTS.md).

*Last updated: 2026-12-13*

---

## 1. What the system does

A student records a lecture. The system:

1. **Listens.** The phone, browser or laptop microphone streams audio to the backend. The audio is cut into short chunks, transcribed to English, and each chunk is scored for off-topic "noise" (side chatter, mic checks).
2. **Sees.** Board photos come from the phone camera or from the ESP32-CAM glasses. People in the photo are blurred (YOLOv8), the slide is enhanced, and its text is read (EasyOCR).
3. **Writes notes.** At the end, Gemini turns the clean transcript and the board captures into structured Markdown notes and a styled Word `.docx`.
4. **Stores everything per user** in Supabase (Postgres + pgvector + Storage), with Row-Level Security.

---

## 2. Architecture

```
 ┌────────────────────┐   HTTP POST JPEG + X-Device-Token    ┌──────────────────────────────┐
 │ ESP32-CAM glasses  │ ───────────────────────────────────► │  FastAPI backend (port 8000) │
 │ esp32_cam_firmware │ ◄─── GET /status (online check) ──── │  audio_input_pipeline/main.py│
 └────────────────────┘                                      │                              │
                                                             │  audio:  stt / semantic /    │
 ┌────────────────────┐  REST (Bearer token)                 │          llm_filter          │
 │  Flutter app       │ ───────────────────────────────────► │  vision: Image_input_pipeline│
 │  mobile_application│  WebSocket /ws/transcript (?token=)  │  notes:  notes_generation.py │
 │  (Android/Web/Win) │ ◄──────────────────────────────────► │  auth / feedback routers     │
 └─────────┬──────────┘                                      └───────┬──────────┬───────────┘
           │ Supabase REST (user's token, RLS)                       │          │ Groq (STT, LLM)
           ▼                                                         ▼          │ Gemini (notes)
 ┌──────────────────────────────────────────────────────────────────────┐       ▼
 │ Supabase: Postgres + pgvector (tables), Auth, Storage buckets        │   external APIs
 │ lecture-audio (private) · lecture-slides · lecture-notes             │
 └──────────────────────────────────────────────────────────────────────┘
```

**Key rules**

- **The backend owns writes.** It connects with `DATABASE_URL` and the Supabase secret key, which bypass RLS.
- **The app reads its own data** directly from Supabase with the user's access token, so RLS limits it to the user's own rows.
- **Ownership comes from the token, never from the request body.** Every session, notes and snapshot endpoint checks that the session belongs to the signed-in user (`_owned_session` in `main.py`). For someone else's data it returns 404, not 403, so ids cannot be probed.
- **WebSocket events** (transcript chunks, snapshots, OCR results) are sent only to the owner of the session.

---

## 3. Repository layout

```
AI-Vision-Notes-FastApi/
├── README.md                     Setup, running and testing guide
├── PROJECT_STRUCTURE.md          This file
├── PROGRESS_AND_IMPROVEMENTS.md  Change log, open items, improvement backlog
├── .env.example                  All backend settings (copy to .env)
├── requirements.txt              Python dependencies for the whole backend
├── notes_generation.py           Notes engine: Gemini -> Markdown -> .docx -> Storage
├── start_backend.bat             Starts the backend (finds .venv\ or venv\)
├── check_status.bat              Diagnostic report: IP, port 8000, Python, /health
│
├── audio_input_pipeline/         FastAPI backend + audio pipeline (the server you run)
├── Image_input_pipeline/         Vision: privacy blur, enhancement, OCR, slide upload
├── mobile_application/           Flutter client (Android, Web, Windows)
├── esp32_cam_firmware/           Arduino firmware for the camera glasses
└── data/audio/                   Local WAV chunks written while recording (git-ignored)
```

---

## 4. Backend: `audio_input_pipeline/`

Run with `python audio_input_pipeline/main.py` (or `start_backend.bat`). Interactive API docs: `http://localhost:8000/docs`.

| File | Lines | Responsibility |
|---|---|---|
| `main.py` | ~1,500 | The FastAPI app. All REST/WebSocket endpoints, the WebSocket `ConnectionManager` (owner-only event routing), the vision bridge (blur → enhance → save → background OCR), glasses endpoints, notes endpoints, CORS, 7-day retention loop. |
| `audio_pipeline.py` | 573 | Live pipeline: mic/WebSocket PCM → `PauseChunker` (cuts at a 0.4 s pause after 3 s, forced cut at 7 s) → WAV on disk → STT worker → DB row → WebSocket push → optional FLAC upload. Flushes run noise scoring and the "is this a lecture?" session check. |
| `stt.py` | 145 | Speech-to-text. Groq `whisper-large-v3` (language `en`, so Urdu speech comes out as English) with local `faster-whisper` as fallback. Drops hallucinated silence chunks. |
| `semantic.py` | 170 | Noise scoring with MiniLM embeddings: topic seed vector, `two_pass` reference (topic + batch centroid), cold/normal thresholds 0.28/0.40, sentence-level MIXED check (0.20), topic guard. |
| `llm_filter.py` | 127 | Groq LLM (`openai/gpt-oss-20b`): noise classifier for `NOISE_SCORING=llm` and `session_is_lecture()` for `SESSION_CHECK`. |
| `db.py` | 634 | Postgres + pgvector access (psycopg pool). On startup checks that every table/column in `schema_postgres.sql` exists. Falls back to in-memory mode if the DB is unreachable. |
| `storage.py` | 165 | Audio chunks to the private `lecture-audio` bucket as FLAC (WAV fallback without PyAV). |
| `authentication/` | ~330 | `/api/v1/auth/*` (register, login, me, logout) backed by Supabase Auth; `get_request_user` dependency. `AUTH_REQUIRED=false` allows token-less requests for local testing only. |
| `feedback/` | ~190 | `/api/v1/feedback` create/list, stored in the `feedback` table. |
| `static/index.html` | | Browser test console served at `/`. |
| `tools/` | | Manual scripts: `record_audio.py`, `stt_test.py`, `ws_client_test.py`, `e2e_test.py`. |

**SQL files (run in the Supabase SQL Editor; the app never creates tables)**

| File | Purpose |
|---|---|
| `schema_postgres.sql` | All tables: the single source of truth, checked by `db.py` at startup |
| `migration_session_management.sql` | Session management columns (user_id, notes_generated, expires_at, …) |
| `supabase_storage.sql` | Creates the private `lecture-audio` bucket |
| `rls_user_policies.sql` | Per-user RLS on tables and Storage |
| `rls_rollback_open_policies.sql` | Rollback to the old open policies |
| `notes_bucket_private.sql` | Makes `lecture-notes` private. **Run only after the new backend + app are deployed.** |

### 4.1 API endpoints

All `/api/v1/*` endpoints except the glasses ones need `Authorization: Bearer <token>`. That rule holds unless `AUTH_REQUIRED=false`.

| Area | Endpoint | Notes |
|---|---|---|
| Health | `GET /health` | status, recording, database mode, models loaded |
| Auth | `POST /api/v1/auth/register`, `/login`, `/logout`; `GET /api/v1/auth/me` | Supabase Auth |
| Sessions | `POST /api/v1/session/start`, `POST /api/v1/session/stop` | one recording at a time on the server |
| | `GET /api/v1/user/{user_id}/session-quota` | max 5 unfinished sessions (`MAX_UNFINISHED_SESSIONS`) |
| | `DELETE /api/v1/session/{id}/inputs`, `POST /api/v1/sessions/cleanup-expired` | retention |
| Transcript | `GET /api/v1/session/{id}/chunks`, `/flagged`, `/containers`, `/clean-transcript` | |
| | `PATCH /api/v1/chunk/{id}/override` (KEEP/DISMISS), `PATCH /api/v1/chunk/{id}/text` (edit) | |
| Vision | `POST /api/v1/vision/process-snapshot` | phone photo → blur + enhance (sync), OCR (background) |
| | `GET /api/v1/vision/snapshot/{id}/ocr`, `POST …/replace`, `PATCH …/preference` | |
| Glasses | `POST /api/v1/glasses/capture`, `GET/POST /api/v1/glasses/heartbeat` | need `X-Device-Token` when `GLASSES_DEVICE_TOKEN` is set |
| | `GET /api/v1/glasses/status` | app's "glasses connected" chip; probes LAN IPs only |
| | `GET /api/v1/glasses/capture`, `/recent-captures`, `/latest-image` | monitor pages: need the device token (`?token=`) |
| Notes | `POST /api/v1/notes/generate` | waits for pending OCR, runs `notes_generation` in a thread |
| | `GET /api/v1/notes/session/{session_id}` | the note row |
| | `GET /api/v1/notes/{session_id}/docx-link` | 5-minute signed Storage link (the app's download button) |
| | `GET /api/v1/notes/{session_id}/docx` | streams the .docx (API clients) |
| | `DELETE /api/v1/notes/by-id/{note_id}` | deletes the .docx in Storage, then the row |
| Feedback | `POST /api/v1/feedback`, `GET /api/v1/feedback` | |
| WebSocket | `/ws/transcript?token=` | live events for the user's own sessions |
| | `/ws/audio?token=` | browser/app streams PCM audio to the pipeline |
| | `/ws/test` | connectivity test |

### 4.2 Live recording flow

```
session/start ─► AudioPipeline.start(session_id)
   mic / ws/audio PCM ─► PauseChunker ─► chunk_00012.wav (data/audio/<session>/)
        ─► stt.transcribe (Groq → local fallback) ─► audio_chunks row
        ─► WebSocket "chunk" event to the owner ─► (optional) FLAC upload
session/stop (title + topic asked in the app) ─► flush:
        semantic.score_batch (two_pass + topic guard) [+ SESSION_CHECK via LLM]
        ─► is_flagged_noise / is_mixed per chunk ─► 10-min audio_containers
```

The user then reviews flagged chunks (KEEP/DISMISS, edit text) in the app.

### 4.3 Board capture flow

```
photo (app) / JPEG (glasses) ─► _vision_pool (1 worker):
     YOLOv8 privacy blur (best.pt) ─► enhance_slide ─► static/snapshots/*.jpg + Supabase
─► WebSocket "snapshot_captured" / "glasses_snapshot" to the session owner
─► _ocr_pool (1 worker): EasyOCR (5–19 s on a 2-core CPU) ─► "ocr_ready" event
```

Glasses captures go to the session that is currently recording. Without an active recording a new `sess_glasses_*` session is created.

---

## 5. Notes engine: `notes_generation.py`

Public entry point: `generate_notes_for_session(session_id, user_id, session_data)`.

| Stage | What happens |
|---|---|
| A | Load the session: from the app's `session_data` payload, else from Supabase/DB. KEEP'd and non-noise chunks use the edited text if any. |
| B | Build a chronological timeline of transcript chunks and board snapshots. Pre-fetch full-resolution images. |
| C | Gemini (models tried in order from `GEMINI_MODELS`). Without a key: offline academic synthesis. |
| D | `_build_docx`: Markdown → styled Word (LaTeX → OMML math, tables, summary callouts, images). |
| E | Upload to the `lecture-notes` bucket. **Nothing is written to the server's disk.** |
| F | Save the `generated_notes` row, mark the session COMPLETED, keep only the 2 newest notes per user (older notes and files are deleted). |

**.docx storage design**

- **Object path:** `<user_id>/<session_id>_<hash12>_notes.docx`. `hash12` is a fingerprint of the Markdown the file was built from.
- **Download:** `docx_download_link()` compares the fingerprint with the current `markdown_content`. If the file is missing, or outdated because the note was edited (the app saves edits straight to Supabase), it rebuilds the `.docx` from Markdown, uploads it, updates the row and deletes the old file. Then it returns a signed link.
- **Old rows:** `docx_storage_path()` also reads old rows: public URLs, and local `C:\…\Desktop\…` paths, which are rebuilt on first download.

---

## 6. Vision: `Image_input_pipeline/`

Imported by `main.py` (`model`, `enhance`, `ocr`, `approve_store`). It also works standalone through `main.py` / `lecture.py`.

| File | Responsibility |
|---|---|
| `best.pt` | Fine-tuned YOLOv8 weights (people/faces) |
| `model.py` | `PrivacyModel`: detection + blur mask (`full_body` / face targets) |
| `enhance.py` | Shadow removal, illumination levelling, contrast ("magic color") |
| `ocr.py` | Lazy EasyOCR reader; writes `ocr_extractions` |
| `approve_store.py` | Uploads approved slides to `lecture-slides`, writes `image_snapshots` |
| `lecture.py`, `main.py` | Standalone camera capture loop / menu (not used by the server) |
| `supabase_schema.sql` | Original vision tables + public `lecture-slides` bucket |

---

## 7. Flutter app: `mobile_application/lib/`

| Folder / file | Responsibility |
|---|---|
| `main.dart`, `app.dart` | Entry point, Material 3 theme, `AuthGate` as home |
| `widgets/auth_gate.dart` | Token in secure storage → `/auth/me` → dashboard, else login |
| **screens/** | |
| `login_screen.dart`, `signup_screen.dart` | Auth UI |
| `dashboard_screen.dart` | Navigation hub |
| `audio_studio_screen.dart` (1,948 lines) | Live recording studio: transcript stream, noise review, board photos, glasses captures, lecture name at stop |
| `board_camera_screen.dart` | Standalone board capture with privacy preview |
| `saved_inputs_screen.dart`, `saved_studio_session_screen.dart` | Saved sessions; synchronized transcript + slides review |
| `saved_notes_screen.dart` | Notes list, Markdown preview, edit, `.docx` download (signed link), delete |
| `feedback_screen.dart`, `privacy_screen.dart` | Feedback, privacy info |
| **services/** | |
| `api_config.dart` | Backend URL (default `localhost:8000`, Android emulator `10.0.2.2:8000`, saved per device) |
| `auth_service.dart`, `auth_session_store.dart` | Login/logout, token in secure storage, `authHeaders()` |
| `audio_service.dart` | Session start/stop, mic streaming over `/ws/audio`, `/ws/transcript`, glasses status |
| `vision_service.dart` | Snapshot upload, OCR polling/watching |
| `notes_service.dart`, `notes_job_service.dart` | Notes generation (background job), `.docx` link, note delete |
| `supabase_service.dart` | Direct Supabase REST reads/writes with the user's token (RLS) |
| `feedback_service.dart` | Feedback API |
| `data/demo_data.dart` | In-memory app state: sessions, notes, quota (5 unfinished) |
| `models/` | `AppUser`, `CapturedImageItem`, `FeedbackItem`, `DemoNote`, `SavedInput`, transcript line |
| `widgets/` | Board preview, full-screen viewer with crop & re-OCR, image loaders (web/native), dialogs |
| `test/` | Smoke test, quota/retention scenario tests (10 tests) |

---

## 8. Glasses firmware: `esp32_cam_firmware/`

| File | Purpose |
|---|---|
| `esp32_cam_firmware.ino` | AI-Thinker ESP32-CAM. Button on IO14 → UXGA capture → POST to backend. Embedded web hub on port 80 (login protected): photo preview, capture, backend IP setting, **Hardware Health** box. Fallback hotspot, mDNS `ai-glasses.local`. |
| `secrets.example.h` | Template. Copy to `secrets.h` (git-ignored): Wi-Fi, backend IP, device token, hotspot password, hub login. |

> **Note:** the latest firmware changes have **not been compiled or tested on hardware yet** (see the progress file).

---

## 9. Database (Supabase Postgres)

Defined in `audio_input_pipeline/schema_postgres.sql`.

| Table | Content |
|---|---|
| `sessions` | One per lecture: owner `user_id`, title, topic, `topic_centroid_vector vector(384)`, status, `notes_generated`, `expires_at` (7-day retention) |
| `audio_chunks` | Transcript chunks: timestamps, text, `edited_text`, embedding, `similarity_score`, `is_flagged_noise`, `is_mixed`, `user_override_status` (KEEP/DISMISS), audio path |
| `audio_containers` | 10-minute groups of chunks with counts and a clean-centroid embedding |
| `image_snapshots` | Board captures: blurred image URL, preference (IMAGE_ONLY / OCR_TEXT_ONLY / BOTH), status |
| `ocr_extractions` | OCR text + confidence per snapshot |
| `generated_notes` | `markdown_content`, `docx_filepath` (Storage object path), title, satisfaction |
| `feedback` | User feedback (kept after sessions are deleted) |

**Storage buckets**

| Bucket | Visibility |
|---|---|
| `lecture-audio` | private |
| `lecture-slides` | public |
| `lecture-notes` | public for now; becomes private with `notes_bucket_private.sql` |

---

## 10. Configuration (`.env`)

The backend reads the root `.env`; `.env.example` documents every key.

| Group | Keys |
|---|---|
| Supabase | `SUPABASE_URL`, `SUPABASE_KEY` (public), `SUPABASE_SECRET_KEY` (backend only), `DATABASE_URL`, `AUDIO_BUCKET`, `SLIDES_BUCKET`, `NOTES_BUCKET` |
| Audio | `GROQ_API_KEY`, `STT_PROVIDER`, `GROQ_STT_MODEL`, `MIN/MAX_CHUNK_SECONDS` (3/7), `NOISE_SCORING` (`two_pass`), `NOISE_LLM_MODEL`, `SESSION_CHECK`, `FLUSH_INTERVAL_SECONDS` (0), `SENTENCE_THRESHOLD` (0.20), `CONTAINER_SECONDS` (600) |
| Vision / glasses | `YOLO_MODEL_PATH`, `GLASSES_DEVICE_TOKEN` |
| Server | `FASTAPI_HOST`, `FASTAPI_PORT`, `CORS_ORIGINS`, `MAX_UNFINISHED_SESSIONS`, `AUTH_REQUIRED` |
| Notes | `GEMINI_API_KEY`, `GEMINI_MODELS` |

---

## 11. Where to change what

| I want to… | Look at |
|---|---|
| Change chunk length / noise thresholds | `.env` → `audio_pipeline.py`, `semantic.py` |
| Change the notes prompt or `.docx` styling | `notes_generation.py` (`_SYSTEM_INSTRUCTION`, `_build_docx`) |
| Add an endpoint | `main.py` (use `CurrentUser` + `_owned_session` for anything per-user) |
| Add a table/column | `schema_postgres.sql` (+ run it in Supabase; `db.py` checks it at startup) |
| Change what the app shows live | `audio_studio_screen.dart` (`_onWsEvent`-style handler) + `ConnectionManager` in `main.py` |
| Change glasses behaviour | `esp32_cam_firmware.ino` + `secrets.h` |
