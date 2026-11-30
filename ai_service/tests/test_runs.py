"""Tests for POST /runs (internal async ask runs)."""

from unittest.mock import AsyncMock, patch

from tests.conftest import minimal_ask_payload

INTERNAL_TOKEN = "test-internal-token"
RUN_HEADERS = {"X-Internal-Token": INTERNAL_TOKEN}


def minimal_run_payload():
    base = minimal_ask_payload()
    return {
        "run_id": 123,
        "wedding_id": 1,
        "auth_context": {"user_id": "u1", "roles": ["member"]},
        **base,
    }


def test_runs_happy_path(client, mock_settings):
    mock_settings.ai_internal_token_stripped = INTERNAL_TOKEN
    with (
        patch("app.main.get_settings", return_value=mock_settings),
        patch("app.config.get_settings", return_value=mock_settings),
        patch("app.services.runs.summarize_context", return_value="Summary."),
        patch(
            "app.services.runs.generate_answer",
            new_callable=AsyncMock,
            return_value="Mocked answer.",
        ),
        patch("app.services.runs.get_retrieved_context_cached", return_value="RAG context."),
        patch("app.services.runs.progress.publish") as publish,
    ):
        response = client.post("/runs", json=minimal_run_payload(), headers=RUN_HEADERS)

    assert response.status_code == 200
    assert response.json()["answer"] == "Mocked answer."

    types = [call.args[1]["type"] for call in publish.call_args_list]
    assert types == ["run.started", "step.started", "run.completed"]
    assert publish.call_args_list[1].args[1]["step"] == "synthesize"
    completed = publish.call_args_list[-1].args[1]
    assert completed["answer"] == "Mocked answer."


def test_runs_unauthorized_without_token(client, mock_settings):
    mock_settings.ai_internal_token_stripped = INTERNAL_TOKEN
    with patch("app.main.get_settings", return_value=mock_settings), patch(
        "app.config.get_settings", return_value=mock_settings
    ):
        response = client.post("/runs", json=minimal_run_payload())

    assert response.status_code == 401
    assert response.json()["detail"] == "unauthorized"


def test_runs_unauthorized_wrong_token(client, mock_settings):
    mock_settings.ai_internal_token_stripped = INTERNAL_TOKEN
    with patch("app.main.get_settings", return_value=mock_settings), patch(
        "app.config.get_settings", return_value=mock_settings
    ):
        response = client.post(
            "/runs",
            json=minimal_run_payload(),
            headers={"X-Internal-Token": "wrong"},
        )

    assert response.status_code == 401