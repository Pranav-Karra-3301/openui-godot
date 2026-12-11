# OpenUI for Godot — Example SSE Backend Server

Minimal Node.js / Bun SSE backend for `openui-godot`. It loads Godot's exported `openui-spec.json`, generates the OpenUI Lang system prompt with `@openuidev/lang-core`, and streams OpenUI Lang responses to Godot's `OpenUISSEClient` over Server-Sent Events (`text/event-stream`).

## Quick Start

```bash
cd examples/server
npm install
npm start
```

The server starts on `http://127.0.0.1:8787` with **zero API keys required** (Mode 3: Offline Mock SSE).

## Operating Modes

Copy `.env.example` to `.env` to configure live inference:

1. **Mode 1 — OpenUI Gateway (Recommended)**
   Set `THESYS_API_KEY` (from the [Thesys Console](https://console.thesys.dev)).
   - Routes to `https://api.thesys.dev/v1/chat/completions` (configurable via `OPENUI_MODEL`, default `openai/gpt-5`).
   - Set `OPENUI_GATEWAY_AUTOFIX=1` to emit `generateSystemPrompt({ cloud: true, library: spec })` so OpenUI Gateway validates and repairs OpenUI Lang mid-stream.
2. **Mode 2 — Direct OpenAI-Compatible Provider**
   Set `OPENAI_API_KEY` (plus optional `OPENAI_BASE_URL` for OpenAI, Nebius Token Factory, Together, etc., and `OPENAI_MODEL`).
   - Uses full local `generateSystemPrompt({ library: spec })` and relays SSE directly to Godot.
3. **Mode 3 — Built-in Offline Mock SSE**
   Automatic when neither key is set (or when the client sends `{"mode": "mock"}`).
   - Matches prompt keywords (`analytics`/`dashboard`, `form`/`booking`, `edit`/`patch`, `tools`/`tickets`, `weather`/`custom`, or default showcase) and streams realistic OpenUI Lang chunks over real HTTP SSE (`data: {"delta": "..."}\n\n`).

## Endpoints

- `GET /health` — Active mode, model, Autofix flag, and loaded spec status.
- `GET /api/prompt` — Inspect the generated OpenUI Lang system prompt (`?cloud=1` or `?editMode=1`).
- `POST /api/chat` — Accepts `{ "messages": [...], "mode": "auto"|"mock"|"gateway"|"openai" }` and streams `text/event-stream`.

## Security Notes

- Keep `THESYS_API_KEY` and `OPENAI_API_KEY` strictly on this server — never embed API keys in your Godot client or exported builds.
- `.env` and `.env.local` are gitignored.
