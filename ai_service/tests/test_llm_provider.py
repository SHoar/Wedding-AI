"""Unit tests for OpenAI → Ollama failover helpers."""

from unittest.mock import MagicMock, patch

from app.llm_provider import (
    COLLECTION_OLLAMA,
    COLLECTION_OPENAI,
    chroma_collection_name,
    is_openai_quota_error,
    llm_ready,
    resolve_chat_provider,
    run_with_chat_failover,
)


def test_is_openai_quota_error_detects_429_status():
    exc = Exception("boom")
    exc.status_code = 429  # type: ignore[attr-defined]
    assert is_openai_quota_error(exc) is True


def test_is_openai_quota_error_detects_insufficient_quota_message():
    assert is_openai_quota_error(RuntimeError("Error code: 429 - insufficient_quota")) is True
    assert is_openai_quota_error(RuntimeError("Credit balance exhausted")) is True


def test_is_openai_quota_error_rejects_generic_500():
    assert is_openai_quota_error(RuntimeError("internal server error")) is False


def test_resolve_chat_provider_ollama_when_no_key(mock_settings):
    mock_settings.openai_api_key_stripped = ""
    mock_settings.llm_fallback_enabled = True
    with patch("app.llm_provider.get_settings", return_value=mock_settings):
        assert resolve_chat_provider() == "ollama"


def test_resolve_chat_provider_openai_when_key_present(mock_settings):
    with patch("app.llm_provider.get_settings", return_value=mock_settings):
        assert resolve_chat_provider() == "openai"


def test_chroma_collection_name_split(mock_settings):
    with patch("app.llm_provider.get_settings", return_value=mock_settings):
        assert chroma_collection_name("openai") == COLLECTION_OPENAI
        assert chroma_collection_name("ollama") == COLLECTION_OLLAMA


def test_llm_ready_with_fallback_and_no_key(mock_settings):
    mock_settings.openai_api_key_stripped = ""
    mock_settings.llm_fallback_enabled = True
    with patch("app.llm_provider.get_settings", return_value=mock_settings):
        assert llm_ready() is True


def test_run_with_chat_failover_retries_on_quota(mock_settings):
    mock_settings.openai_api_key_stripped = "sk-fake"
    mock_settings.llm_fallback_enabled = True
    mock_settings.ollama_chat_model = "gemma3:4b"
    calls = []

    def fn(provider, model_name, timeout):
        calls.append((provider, timeout))
        if provider == "openai":
            raise RuntimeError("Error code: 429 - insufficient_quota")
        return f"ok:{provider}"

    with patch("app.llm_provider.get_settings", return_value=mock_settings):
        result = run_with_chat_failover(fn, model_name="gpt-5-nano", timeout=10.0)

    assert result == "ok:ollama"
    assert calls == [("openai", 10.0), ("ollama", None)]


def test_run_with_chat_failover_does_not_retry_non_quota(mock_settings):
    mock_settings.openai_api_key_stripped = "sk-fake"
    mock_settings.llm_fallback_enabled = True

    def fn(provider, model_name, timeout):
        raise RuntimeError("connection reset")

    with patch("app.llm_provider.get_settings", return_value=mock_settings):
        try:
            run_with_chat_failover(fn, model_name="gpt-5-nano", timeout=10.0)
            raised = False
        except RuntimeError as exc:
            raised = True
            assert "connection reset" in str(exc)
    assert raised
