# AI Vision Notes: Progress & Improvements

This file tracks what has been done, what is waiting on someone, and what should be improved next. For how the code is organised, see [PROJECT_STRUCTURE.md](PROJECT_STRUCTURE.md).

*Last updated: 2026-12-13*

**Legend:** ✅ done and tested · 🟡 done, needs a real-world test · ⏳ waiting on a person · 🔲 not started

---

## 1. Current status at a glance

| Area | Status |
|---|---|
| Live audio → transcript → noise review | ✅ working (Groq STT, `two_pass` scoring, session check) |
| Board capture (phone) → blur → enhance → OCR | ✅ working |
| Notes generation (Gemini → Markdown → .docx) | ✅ working; the .docx now lives only in Supabase Storage |
| Per-user auth + RLS | ✅ live on the team database |
| Glasses (ESP32-CAM) backend endpoints | ✅ secured with a device token (tested with a simulated device) |
| Glasses firmware (web hub login + Hardware Health) | 🟡 written, **never compiled**, because no hardware is available |
| Documentation | 🟡 README partly outdated; these two files added |

---

## 2. Recent changes (December 2026, not yet committed)

### 2.1 Configuration

- ✅ The root `.env.example` now matches the tuned values the pipeline actually uses:
  - `SENTENCE_THRESHOLD` 4 → **0.20**. The old value was not a similarity score, so it broke the MIXED-chunk check.
  - `NOISE_SCORING` embedding → **two_pass**.
  - Chunk length 2–10 s → **3–7 s**.
  - `FLUSH_INTERVAL_SECONDS` → **0**.
  - `CONTAINER_SECONDS` → **600**.
  - `NOISE_LLM_MODEL` llama3-8b-8192 (retired by Groq) → **openai/gpt-oss-20b**.
  - Added `SESSION_CHECK`, `GLASSES_DEVICE_TOKEN` and `CORS_ORIGINS`.
  - Removed the unused `REVIEW_TIMEOUT_SECONDS`.
- ✅ `.gitignore`: added `esp32_cam_firmware/secrets.h` and `/data/` (recorded lecture audio).
- ✅ `start_backend.bat` / `check_status.bat` work from any folder, detect `.venv\` or `venv\`, and the status check uses `/health`.

### 2.2 Security (backend)

| Change | Before | After | Test |
|---|---|---|---|
| Glasses device token | anyone on the network could upload photos into the recording session | `POST /glasses/capture` and heartbeat need `X-Device-Token` (constant-time compare) | ✅ 23/23 checks (token set), 15/15 (token unset) |
| Glasses monitor pages | open | need the device token (`?token=`); closed if no token is configured | ✅ included above |
| WebSocket privacy | glasses snapshots and OCR results were broadcast to **all** connected users | sent only to the session owner | ✅ |
| Monitor HTML | values inserted raw (XSS) | HTML-escaped | ✅ |
| Glasses status probe | backend would fetch any IP given to it (SSRF) | only private/LAN IPs | ✅ |
| CORS | fixed list | localhost + private-LAN origins on any port, plus `CORS_ORIGINS` | ✅ 12/12 checks |

### 2.3 Notes .docx moved to Supabase Storage (no Desktop files)

**Before:** the backend wrote `.docx` and `.json` files to the server PC's Desktop/Documents. Downloads failed on other machines, edited notes still downloaded the old file, and deleting a note left its file behind.

**After:**

- 🟡 The .docx is generated in memory and uploaded to the `lecture-notes` bucket under the user's own folder.
- 🟡 **Download** uses a 5-minute signed link (`GET /notes/{session_id}/docx-link`). This keeps working after the bucket is made private.
- 🟡 **Edited notes** stay fresh. The file name carries a fingerprint of the Markdown. If the note was edited in the app, the .docx is rebuilt on the next download and the old file is removed.
- 🟡 **Delete** (`DELETE /notes/by-id/{note_id}`) removes the file first, then the database row. If Storage fails, the row is kept, so nothing is orphaned.
- 🟡 Old notes saved with a Desktop path are rebuilt from their Markdown the first time they are downloaded.
- ✅ Tested against a simulated Supabase server: **57/57 checks pass** (upload, signed link, edit → rebuild, delete, quota cleanup, path-traversal rejection).
- 🟡 Not yet tested against the real Supabase project.

### 2.4 Flutter app

- ✅ Deleted 48 dead duplicate files (`lib/models/screens|services|theme|widgets`, `models_backup/`). They were unreferenced; analyzer issues went from 25 to 22, with no new ones.
- ✅ Fixed 4 tests that were already failing (quota limit is 5, not 2; secure-storage mock in the smoke test). **`flutter test`: 10/10 pass.**
- 🟡 The Saved Notes screen downloads through the signed link and deletes through the backend, with offline fallback and an error message shown to the user.

### 2.5 Glasses firmware (`esp32_cam_firmware.ino`): 🟡 not compiled

- Wi-Fi, hotspot and hub credentials moved out of the code into `secrets.h` (git-ignored). The template is `secrets.example.h`.
- Sends the device token on upload and heartbeat.
- Web hub on port 80 is login-protected (Basic auth). Action buttons carry a per-boot form key (CSRF protection).
- New **Hardware Health** box: camera, PSRAM, Wi-Fi signal, button presses, backend reachability, last upload result, uptime, free memory, last reboot reason. It has Refresh and Test-backend buttons.
- If the camera fails, the board keeps running so the hub can show the error. Uploads count as successful only on HTTP 2xx.

> **Warning:** don't commit `esp32_cam_firmware.ino` or `secrets.example.h` until they have been compiled and flashed on a real board.

---

## 3. To-do list for the team (⏳)

| # | Task | Who / when |
|---|---|---|
| 1 | Test the full flow in the real app: record → stop → generate notes → download → edit → download again → delete | before committing |
| 2 | Commit the changes, **excluding** the firmware `.ino` and `secrets.example.h` | after step 1 |
| 3 | Stop tracking recorded audio: `git rm -r --cached data/` (2,157 WAV files are in git) | with the commit |
| 4 | **Change the router Wi-Fi password.** The old one is in the git history. | soon |
| 5 | Set `GLASSES_DEVICE_TOKEN` in `.env` and in `secrets.h` (same value) | before using glasses |
| 6 | Run `audio_input_pipeline/notes_bucket_private.sql` to make `lecture-notes` private | only after everyone runs the new backend + app |
| 7 | Compile and flash the firmware, test the hub login and Hardware Health, then commit it | when hardware is available |
| 8 | Change the default hub password in `secrets.h` (`glasses-hub`) | when flashing |

---

## 4. Improvement backlog

### High priority

| Item | Why it matters | Suggested fix |
|---|---|---|
| **One recording at a time** | `main.py` has a single global `AudioPipeline`. If a second user starts a session, the first one is interrupted. | Short term: document it and reject the second start with a clear message. Long term: one pipeline per session, keyed by `session_id`. |
| **README is outdated** | Still describes old env values, Desktop .docx files and the open glasses endpoints | Update setup, env table, glasses section and limitations; link these two files |
| **No automated backend tests / CI** | Today's checks are scratch scripts that were not kept in the repo | Add `pytest` tests (auth, ownership, glasses token, docx storage with a fake Supabase) and a GitHub Actions workflow running `pytest` + `flutter analyze` + `flutter test` |
| **Real-Supabase test of signed links / private bucket** | Only tested against a simulated server | Run step 1 of the to-do list, then step 6 |

### Medium priority

| Item | Why it matters | Suggested fix |
|---|---|---|
| `google-generativeai` package is deprecated | Works today through the fallback, but will stop getting updates | Make `google-genai` the only SDK in `requirements.txt` |
| ESP32 hub uses HTTP Basic auth over plain HTTP | Password is visible to anyone sniffing the same Wi-Fi | Acceptable on a private hotspot; document it. Use a separate network for the glasses. |
| Groq free tier limits | Many users recording at once can hit the rate limit | Monitor 429s, keep the `faster-whisper` fallback, consider a paid tier for demos |
| Orphan .docx when the backend is offline | If the app deletes a note through the offline fallback, the Storage file stays | Small periodic cleanup: files whose session has no note row |
| `audio_studio_screen.dart` is ~1,950 lines | Hard to review and change | Split into widgets: transcript list, review panel, board strip, controls |
| Analyzer warnings (22) | Unused imports, deprecated APIs | Clean them up in one small PR |
| Vision and OCR each use a single worker | OCR takes 5–19 s per photo on a 2-core CPU, so a burst of photos queues up | Fine for one classroom; for more, run OCR on a GPU or in a separate worker |

### Low priority / nice to have

- Show "notes are being rebuilt" in the app when an edited note's .docx is regenerated on download (the first download after an edit takes a few seconds longer).
- Expose the session check result ("this does not look like a lecture") more clearly in the UI.
- Add a `/health` field for Storage reachability.
- Move the glasses monitor HTML from `main.py` into a template file.

---

## 5. Known limitations (document these for users)

1. **One lecture recording at a time per backend server.**
2. Speech in Urdu is transcribed **as English translation** (Whisper `language=en`).
3. Recorded data is deleted after **7 days** unless notes are generated. Each user keeps their **2 newest** notes.
4. Glasses must be on the **same Wi-Fi/LAN** as the backend.
5. Without `GEMINI_API_KEY`, notes are produced by the simpler offline synthesis.
