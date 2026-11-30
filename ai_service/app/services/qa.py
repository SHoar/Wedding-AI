"""Q&A answer generation using PydanticAI agent."""

from pydantic_ai import Agent
from pydantic_ai.messages import PartDeltaEvent, TextPartDelta

from app.llm_provider import (
    ProviderName,
    chat_model_name,
    create_qa_pydantic_agent,
    run_with_chat_failover_async,
)
from app.services.summarization import normalize_llm_content

SYSTEM_PROMPT = """
You are an operations copilot for a wedding coordination dashboard.
Use the provided planning context and relevant documentation to answer clearly and concretely.

Rules:
- If data is missing, say so explicitly.
- Prefer concise, practical answers.
- For schedule questions, mention exact times if provided.
- For guest or task summaries, provide actionable next steps.
- When you use information from the "Relevant documentation" section, cite the source (e.g. "According to guests.md..." or "As noted in the docs...").
""".strip()

PROMPT_TEMPLATE = """## Question
{question}

## Wedding Context
{context_summary}

## Relevant Documentation
{retrieved_context}

## Instructions
Answer the question using the wedding context and documentation above. Cite sources when using documentation."""


def create_qa_agent(model: str = "gpt-5-nano", provider: ProviderName = "openai") -> Agent:
    """Create a PydanticAI agent for Q&A. Model/provider can be overridden for tests."""
    return create_qa_pydantic_agent(provider, SYSTEM_PROMPT, model_name=model)


def get_qa_agent(model: str = "gpt-5-nano", provider: ProviderName = "openai") -> Agent:
    """Return a fresh Q&A agent for the provider (not cached across providers)."""
    return create_qa_agent(model=model, provider=provider)


def _build_prompt(question: str, context_summary: str, retrieved_context: str) -> str:
    """Build structured prompt with sections. Use placeholder when no docs."""
    doc_section = retrieved_context.strip() if retrieved_context else "No additional documentation provided."
    return PROMPT_TEMPLATE.format(
        question=question.strip(),
        context_summary=context_summary.strip(),
        retrieved_context=doc_section,
    )


async def generate_answer(
    question: str,
    context_summary: str,
    retrieved_context: str = "",
    *,
    agent: Agent | None = None,
    model: str | None = None,
) -> str:
    """
    Generate an answer using the Q&A agent.
    Falls back to Ollama on OpenAI quota/rate-limit errors unless agent is injected.
    """
    prompt = _build_prompt(question, context_summary, retrieved_context)

    if agent is not None:
        result = await agent.run(prompt)
        output = getattr(result, "output", None)
        if output is None:
            output = getattr(result, "data", None)
        return normalize_llm_content(output or result).strip()

    async def _call(provider: ProviderName, model_name: str | None):
        name = model_name or chat_model_name(provider)
        # For openai primary prefer caller model; ollama failover uses ollama model name.
        use_model = model if provider == "openai" and model else name
        qa = get_qa_agent(model=use_model, provider=provider)
        result = await qa.run(prompt)
        output = getattr(result, "output", None)
        if output is None:
            output = getattr(result, "data", None)
        return normalize_llm_content(output or result).strip()

    return await run_with_chat_failover_async(_call, model_name=model)


async def stream_answer(
    question: str,
    context_summary: str,
    retrieved_context: str = "",
    *,
    agent: Agent | None = None,
    model: str | None = None,
):
    """
    Async generator that yields text deltas from the Q&A agent.
    Yields dicts {"type": "delta", "content": "..."} for SSE.
    """
    prompt = _build_prompt(question, context_summary, retrieved_context)

    async def _stream_from(qa: Agent):
        async for event in qa.run_stream_events(prompt):
            if isinstance(event, PartDeltaEvent) and isinstance(event.delta, TextPartDelta):
                if event.delta.content_delta:
                    yield {"type": "delta", "content": event.delta.content_delta}

    if agent is not None:
        async for chunk in _stream_from(agent):
            yield chunk
        return

    from app.config import get_settings
    from app.llm_provider import is_openai_quota_error, resolve_chat_provider

    provider = resolve_chat_provider()
    use_model = model or chat_model_name(provider)
    qa = get_qa_agent(model=use_model, provider=provider)
    try:
        async for chunk in _stream_from(qa):
            yield chunk
    except Exception as exc:
        s = get_settings()
        if provider == "openai" and s.llm_fallback_enabled and is_openai_quota_error(exc):
            ollama_qa = get_qa_agent(model=s.ollama_chat_model, provider="ollama")
            async for chunk in _stream_from(ollama_qa):
                yield chunk
        else:
            raise
