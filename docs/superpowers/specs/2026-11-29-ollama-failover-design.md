# Ollama Failover Design (Chat + Embeddings)

**Date:** 2026-11-29  
**Status:** Approved for implementation  
**Related plan:** Ollama LLM Failover

## Summary

OpenAI remains the primary LLM and embedding provider. When `OPENAI_API_KEY` is missing or OpenAI returns **429**, **402**, or an insufficient-quota error, the AI service automatically retries with local **Ollama**:

- Chat: `gemma3:4b` (default; override via `OLLAMA_CHAT_MODEL`, e.g. `gemma4:26b` on high-RAM hosts)
- Embeddings: `nomic-embed-text`

Generic 5xx from OpenAI does **not** trigger failover (one OpenAI retry path is out of scope; those errors fail the request).

## Behavior

1. If the API key is empty and `LLM_FALLBACK_ENABLED=true` → use Ollama immediately.
2. If OpenAI succeeds → return with `provider=openai` / OpenAI model name.
3. If OpenAI raises a quota/rate-limit error → one retry with Ollama for that call.
4. Chroma uses `wedding_ai_docs` for OpenAI embeddings and `wedding_docs_ollama` for Ollama so vector spaces never mix.
5. Health reports configured OpenAI model plus Ollama reachability when fallback is enabled.

## Config

| Variable | Default |
|----------|---------|
| `OLLAMA_BASE_URL` | `http://127.0.0.1:11434` |
| `OLLAMA_CHAT_MODEL` | `gemma3:4b` |
| `OLLAMA_EMBEDDING_MODEL` | `nomic-embed-text` |
| `LLM_FALLBACK_ENABLED` | `true` |

k3d sets `OLLAMA_BASE_URL=http://host.docker.internal:11434` and adds a hostAlias so the AI pod can reach Ollama on the Mac.

## Non-goals

- Ollama-as-primary via `LLM_PROVIDER=ollama`
- Failover on arbitrary 5xx
- Changes to Rails ask_jobs / ActionCable
