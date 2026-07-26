# Permissions

## Input Monitoring

The toggle shortcut uses native registered-hot-key delivery and needs no
protected permission. Hold-to-mute uses a listen-only Core Graphics event tap
to observe its configured key-down and key-up. macOS requires **System Settings
> Privacy & Security > Input Monitoring** permission for that hold listener.

MicMute preflights this permission without prompting at startup. A user can
request it or open the relevant System Settings pane from onboarding/settings.
When unavailable:

- the toggle shortcut remains globally available;
- hold-to-mute does not start;
- the menu explains that only hold-to-mute is unavailable while continuing to
  show verified microphone state;
- manual menu-bar mute remains available;
- the app polls the grant state while running, so returning from System Settings
  resumes registration automatically; activation, manual recheck, and wake also
  retry it.

An ad-hoc signature identifies one exact binary. Rebuilding such a binary can
leave an enabled-looking but stale System Settings row that no longer grants the
new copy access. `scripts/run-app.sh` uses a local Apple Development identity
when available so the app has a stable designated requirement across rebuilds.
If a stale row already exists, remove it, add the current `MicMute.app`, and
enable it once more.

The event-tap callback compares only key code, supported modifier flags, and the
auto-repeat bit against the saved hold shortcut. It does not convert unrelated
keys to text, save them, or log them. Native toggle registration delivers only
the configured combination and suppresses repeat until key release.

## Permissions not requested

- **Microphone:** no audio stream is opened.
- **Accessibility:** MicMute does not inspect or control other apps.
- **Automation / Apple Events:** no meeting-app control.
- **Network / local network:** no network client or server.
- **Administrator:** no helper, driver, kernel extension, or system extension.

The application `Info.plist` intentionally contains no microphone,
Accessibility/Apple Events, camera, contacts, location, or network usage key.
