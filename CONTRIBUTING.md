# Contributing

Thank you for improving MicMute.

## Before changing code

1. Read `AGENTS.md`, `docs/WORKFLOW.md`, and the relevant part of `SPEC.md`.
2. Preserve the “no false safety” guarantee: never publish muted before read-back.
3. Keep audio, keyboard content, network clients, telemetry, meeting-app control,
   privileged helpers, and unnecessary permissions out of scope.
4. Use one plan under `docs/plans/active/` for ordered or multi-session work.

## Development

```sh
swift test --parallel
./scripts/check.sh
```

Add focused tests for every state/control change. Hardware changes need a
compatibility row with device/OS, UID redacted as appropriate, advertised
capabilities, actual mechanism, latency, disconnect behavior, and restoration.

Never run the destructive probe on another person’s microphone. The guarded
round trip must begin from verified active state and restore before completion.

## Pull requests

Describe observable behavior, product authority, changed surfaces, validation,
privacy/permission impact, hardware actually exercised, and unresolved risks.
Do not mark simulated hardware as physically verified.
