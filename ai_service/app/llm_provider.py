"""OpenAI-primary LLM/embedding factories with Ollama failover helpers."""

from __future__ import annotations

import logging
from typing import Any, Literal

import httpx
from langchain_ollama import ChatOllama, OllamaEmbeddings
from langchain_openai import ChatOpenAI, OpenAIEmbeddings
from pydantic_ai import Agent
from pydantic_ai.providers.openai import OpenAIProvider
from pydantic_ai.settings import ModelSettings

try:
    from pydantic_ai.models.openai import OpenAIChatModel as _OpenAIChatModel
except ImportError:  # pydantic-ai < v2
    from pydantic_ai.models.openai import OpenAIModel as _OpenAIChatModel

from app.config import get_settings

logger = logging.getLogger(__name__)

ProviderName = Literal["openai", "ollama"]

COLLECTION_OPENAI = "wedding_ai_docs"
COLLECTION_OLLAMA = "wedding_docs_ollama"
# Cap Ollama context so large chat models do not allocate a huge window (slow + RAM-heavy).
OLLAMA_NUM_CTX = 8192


def is_openai_quota_error(exc: BaseException) -> bool:
    """True for missing-credit / rate-limit style OpenAI failures."""
    status = getattr(exc, "status_code", None) or getattr(exc, "status", None)
    if status in (402, 429):
        return True

    response = getattr(exc, "response", None)
    if response is not None:
        code = getattr(response, "status_code", None)
        if code in (402, 429):
            return True

    body = ""
    for attr in ("body", "message", "args"):
        val = getattr(exc, attr, None)
        if val:
            body += f" {val}"
    text = f"{type(exc).__name__} {exc} {body}".lower()
    markers = (
        "insufficient_quota",
        "exceeded your current quota",
        "credit balance",
        "billing",
        "rate_limit",
        "rate limit",
        "429",
        "402",
        "too many requests",
    )
    return any(m in text for m in markers)


def resolve_chat_provider() -> ProviderName:
    """Prefer OpenAI when a key is present; otherwise Ollama if fallback is on."""
    s = get_settings()
    if s.openai_api_key_stripped:
        return "openai"
    if s.llm_fallback_enabled:
        return "ollama"
    return "openai"


def resolve_embedding_provider() -> ProviderName:
    return resolve_chat_provider()


def chroma_collection_name(provider: ProviderName | None = None) -> str:
    p = provider or resolve_embedding_provider()
    return COLLECTION_OLLAMA if p == "ollama" else COLLECTION_OPENAI


def chat_model_name(provider: ProviderName | None = None) -> str:
    s = get_settings()
    p = provider or resolve_chat_provider()
    if p == "ollama":
        return s.ollama_chat_model
    return s.openai_qa_model or s.openai_model


def _timeout_for(provider: ProviderName, timeout: float | None) -> float:
    s = get_settings()
    if provider == "ollama":
        # Never inherit a short OpenAI/ask timeout onto local generation.
        base = s.ollama_http_timeout
        if timeout is None:
            return base
        return max(float(timeout), base)
    if timeout is not None:
        return timeout
    if s.llm_fallback_enabled:
        return s.openai_failover_timeout
    return s.ai_http_timeout


def langchain_chat(provider: ProviderName, model_name: str | None = None, timeout: float | None = None):
    """Return a LangChain chat model for the given provider."""
    s = get_settings()
    name = model_name or chat_model_name(provider)
    to = _timeout_for(provider, timeout)
    if provider == "ollama":
        return ChatOllama(
            model=name,
            base_url=s.ollama_base_url_stripped,
            temperature=0,
            timeout=to,
            num_ctx=OLLAMA_NUM_CTX,
        )
    return ChatOpenAI(
        model=name,
        temperature=0,
        timeout=to,
        api_key=s.openai_api_key_stripped or None,
    )


def embedding_model(provider: ProviderName | None = None):
    """Return an embeddings client for OpenAI or Ollama."""
    s = get_settings()
    p = provider or resolve_embedding_provider()
    if p == "ollama":
        return OllamaEmbeddings(
            model=s.ollama_embedding_model,
            base_url=s.ollama_base_url_stripped,
        )
    return OpenAIEmbeddings(
        model=s.openai_embedding_model,
        openai_api_key=s.openai_api_key_stripped or None,
        request_timeout=s.ai_http_timeout,
    )


def create_qa_pydantic_agent(
    provider: ProviderName,
    system_prompt: str,
    model_name: str | None = None,
) -> Agent:
    """Build a PydanticAI agent bound to OpenAI or Ollama (OpenAI-compatible)."""
    s = get_settings()
    name = model_name or chat_model_name(provider)
    model_settings: ModelSettings | None = None
    if provider == "ollama":
        ollama_timeout = s.ollama_http_timeout
        from openai import AsyncOpenAI

        ollama_client = AsyncOpenAI(
            base_url=s.ollama_openai_compatible_base_url,
            api_key="ollama",
            timeout=ollama_timeout,
        )
        model = _OpenAIChatModel(
            name,
            provider=OpenAIProvider(openai_client=ollama_client),
        )
        model_settings = ModelSettings(
            timeout=ollama_timeout,
            temperature=0,
            extra_body={"options": {"num_ctx": OLLAMA_NUM_CTX}},
        )
    else:
        model = _OpenAIChatModel(
            name,
            provider=OpenAIProvider(api_key=s.openai_api_key_stripped or "openai"),
        )
        model_settings = ModelSettings(
            timeout=_timeout_for("openai", None),
            temperature=0,
        )
    return Agent(model=model, system_prompt=system_prompt, model_settings=model_settings)


def ollama_reachable(timeout: float = 2.0) -> bool:
    """Cheap probe of the Ollama /api/tags endpoint."""
    s = get_settings()
    url = f"{s.ollama_base_url_stripped}/api/tags"
    try:
        with httpx.Client(timeout=timeout) as client:
            resp = client.get(url)
            return resp.status_code == 200
    except Exception:
        return False


def llm_ready() -> bool:
    """True if OpenAI key is set, or fallback is enabled (Ollama attempted at call time)."""
    s = get_settings()
    if s.openai_api_key_stripped:
        return True
    return bool(s.llm_fallback_enabled)


def run_with_chat_failover(sync_fn, *, model_name: str | None = None, timeout: float | None = None) -> Any:
    """
    Call sync_fn(provider, model_name, timeout). On OpenAI quota errors, retry with Ollama.
    """
    s = get_settings()
    primary = resolve_chat_provider()
    try:
        return sync_fn(primary, model_name, timeout)
    except Exception as exc:
        if (
            primary == "openai"
            and s.llm_fallback_enabled
            and is_openai_quota_error(exc)
        ):
            logger.warning("openai_quota_failover", extra={"error": str(exc)})
            # Pass None so Ollama uses OLLAMA_HTTP_TIMEOUT, not the OpenAI fail-fast budget.
            return sync_fn("ollama", s.ollama_chat_model, None)
        raise


async def run_with_chat_failover_async(async_fn, *, model_name: str | None = None) -> Any:
    """Async variant of run_with_chat_failover."""
    s = get_settings()
    primary = resolve_chat_provider()
    try:
        return await async_fn(primary, model_name)
    except Exception as exc:
        if (
            primary == "openai"
            and s.llm_fallback_enabled
            and is_openai_quota_error(exc)
        ):
            logger.warning("openai_quota_failover", extra={"error": str(exc)})
            return await async_fn("ollama", s.ollama_chat_model)
        raise
