# Diagnostics

MicMute keeps a bounded in-memory technical event buffer and mirrors event names
to OSLog under subsystem `app.micmute`.

| Field | Purpose | Privacy treatment |
|---|---|---|
| timestamp | ordering and timing | local wall-clock time |
| level | info/warning/error | fixed enum |
| category/event | component and outcome | fixed technical vocabulary |
| device | correlate device failures | SHA-256 hash prefix; raw UID excluded |
| action | toggle/hold/manual/lifecycle | fixed enum |
| state/mechanism | verified result | fixed enum |
| latencyMs | performance diagnosis | numeric string |
| error/reason | local failure/recovery | sanitized and truncated to 160 scalars |

No key code, typed character, app name, window title, URL, meeting information,
or audio value is a diagnostic field. Export is available only from Privacy
settings and writes only to the user-selected local path.
