"""Execute an async ask run: progress events + existing summarize/RAG/answer pipeline."""

import asyncio
import logging

from app import progress
from app.config import get_settings
from app.retrieval import get_retrieved_context_cached
from app.schemas import AskRequest, RunRequest
from app.services.context import build_context_markdown
from app.services.qa import generate_answer
from app.services.summarization import summarize_context

logger = logging.getLogger(__name__)


async def execute_run(payload: RunRequest, store: object) -> str:
    """Run the ask pipeline for a Sidekiq job; publish Redis progress events."""
    run_id = payload.run_id
    question = payload.question.strip()

    progress.publish(run_id, {"type": "run.started"})
    progress.publish(run_id, {"type": "step.started", "step": "synthesize"})

    try:
        ask_payload = AskRequest(
            question=question,
            wedding=payload.wedding,
            guests=payload.guests,
            tasks=payload.tasks,
            guestbook_entries=payload.guestbook_entries,
        )
        settings = get_settings()
        context_markdown = build_context_markdown(ask_payload)
        summarization_model = settings.openai_summarization_model or settings.openai_model
        from app.llm_provider import chat_model_name

        qa_model = chat_model_name()

        context_summary, retrieved_context = await asyncio.gather(
            asyncio.to_thread(
                summarize_context,
                context_markdown,
                summarization_model,
                None,  # provider-aware timeouts (OpenAI fail-fast / Ollama long)
            ),
            asyncio.to_thread(get_retrieved_context_cached, question, store),
        )

        answer = await generate_answer(
            question,
            context_summary,
            retrieved_context,
            model=qa_model,
        )
        if not answer:
            raise RuntimeError("AI returned an empty answer.")

        progress.publish(run_id, {"type": "run.completed", "answer": answer})
        return answer
    except Exception as exc:
        logger.exception("ask run %s failed", run_id)
        progress.publish(run_id, {"type": "run.failed", "error": str(exc)})
        raise