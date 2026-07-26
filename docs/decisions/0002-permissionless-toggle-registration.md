# Decision: Permissionless Toggle Registration

Date: 2026-07-23

## Status

Accepted

## Context

Toggle needs one configured press, while hold-to-mute needs both key-down and
key-up. Using a broad listen-only event tap for both made the primary toggle
depend on Input Monitoring and on fragile TCC identity state. A user-selected
Command-E shortcut persisted correctly but could not reach the app despite an
enabled-looking stale permission row.

## Decision

Register the toggle combination with macOS through `RegisterEventHotKey` and
listen for its registered press/release events. Keep the Core Graphics event tap
only for hold-to-mute. Registered toggle events suppress repeats until release.

## Consequences

- Toggle and manual mute work without protected permission.
- Input Monitoring is requested only for hold-to-mute release observation.
- A chosen shortcut may take precedence over an application command; known
  conflicts remain advisory and registration failure is shown explicitly.
- Carbon is an additional Apple framework dependency for this focused legacy
  API; no third-party dependency or Accessibility permission is introduced.
