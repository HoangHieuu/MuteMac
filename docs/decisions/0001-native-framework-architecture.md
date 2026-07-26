# Decision: Native Framework Architecture

Date: 2026-07-23

## Status

Accepted

## Context

`SPEC.md` requires a native, minimal, fully offline macOS 15+ utility with Core
Audio control, global key-down/key-up, launch at login, local settings, and no
telemetry or unnecessary permission.

## Decision

Use Swift/SwiftUI with focused AppKit integration and only Apple frameworks.
Build the shared behavior as `MicMuteCore`, serialize device work in the
`MicrophoneController` actor, and expose the same implementation to the GUI,
probe, and XCTest suite. Use a Swift Package plus repository app-bundle script
instead of adding a generated Xcode-project dependency.

Use Core Graphics listen-event access for hold-to-mute key-down/key-up. Do not
use Accessibility automation, third-party shortcut/audio packages, a virtual
driver, or an audio stream. Toggle registration is superseded by
`0002-permissionless-toggle-registration.md`.

## Consequences

- The offline/privacy claim is directly auditable and supply-chain surface is
  minimal.
- Pure domain behavior and real HAL behavior share protocol boundaries.
- AppKit remains necessary for nonactivating overlays and shortcut capture.
- Direct release signing/notarization is a separate credentialed step.
- Mac App Store/sandbox feasibility must be evaluated separately.
