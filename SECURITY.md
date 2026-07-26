# Security Policy

## Supported versions

Until the first public release, only the current `main` branch is supported.

## Reporting

Do not open a public issue for a vulnerability, privacy leak, permission bypass,
unsafe volume restoration, or false muted state. Use the repository’s private
security-advisory channel once the repository is published. A public security
contact address still needs to be supplied by the repository owner.

Include the macOS version, device category, reproduction steps, actual/expected
state, whether volume changed, and whether recovery succeeded. Do not attach
audio, typed content, credentials, or unredacted diagnostic data.

## High-priority classes

- Reporting muted after failed or unstable verification
- Restoring volume to the wrong UID/channel layout
- Losing hold state without safe recovery
- Capturing or transmitting audio/keyboard/application content
- Requesting broader permission than Input Monitoring
- Introducing network/telemetry behavior without product authority
