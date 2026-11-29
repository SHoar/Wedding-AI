# Task 8 Report

## Hardening: fail AiAskRun on unexpected job errors

After `AiAskRunJob` marks a run `running`, any failure now marks the run `failed` with `error_message` set from the exception:

- `AiAgentClient::RequestError`: mark failed, swallow (no Sidekiq retry).
- Other `StandardError`: mark failed, then re-raise so Sidekiq can retry.

Specs cover both paths: RequestError does not re-raise; unexpected errors re-raise after persisting failed state.