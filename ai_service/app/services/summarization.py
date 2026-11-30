"""Context summarization for downstream Q&A using LangChain."""

from typing import Any

from langchain_core.prompts import ChatPromptTemplate

from app.llm_provider import langchain_chat, run_with_chat_failover

SYSTEM_PROMPT_SUMMARY = (
    "You summarize wedding planning context for downstream Q&A. Keep facts, remove fluff."
)
HUMAN_TEMPLATE = "Summarize the context below in bullet points grouped by schedule, guests, and tasks.\n\n{context}"


def normalize_llm_content(content: Any) -> str:
    """Normalize LangChain/LLM response content to a single string."""
    if content is None:
        return ""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        normalized_parts: list[str] = []
        for part in content:
            if isinstance(part, dict) and "text" in part:
                normalized_parts.append(str(part["text"]))
            else:
                normalized_parts.append(str(part))
        return " ".join(normalized_parts).strip()
    return str(content)


def _summarize_once(
    provider: str,
    model_name: str | None,
    timeout: float | None,
    context_markdown: str,
) -> str:
    summary_prompt = ChatPromptTemplate.from_messages(
        [
            ("system", SYSTEM_PROMPT_SUMMARY),
            ("human", HUMAN_TEMPLATE),
        ]
    )
    llm = langchain_chat(provider, model_name=model_name, timeout=timeout)  # type: ignore[arg-type]
    chain = summary_prompt | llm
    result = chain.invoke({"context": context_markdown})
    summary = normalize_llm_content(getattr(result, "content", result))
    return summary.strip()


def summarize_context(
    context_markdown: str,
    model: str = "gpt-5-nano",
    timeout: float | None = None,
) -> str:
    """
    Summarize wedding context markdown into bullet points for the Q&A agent.
    Uses OpenAI when available; falls back to Ollama on quota/rate-limit errors.
    """

    def _call(provider, model_name, to):
        # Prefer explicit model for openai primary; ollama failover uses ollama chat model.
        name = model if provider == "openai" else model_name
        return _summarize_once(provider, name, to, context_markdown)

    return run_with_chat_failover(_call, model_name=model, timeout=timeout)
