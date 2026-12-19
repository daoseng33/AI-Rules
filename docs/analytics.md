# Analytics and Tracking

**A user-facing feature ships with the events that show whether it is used
and whether it works. Events are typed, fire once when the outcome is known,
carry no personal data, and never change what the user sees.**

These rules cover product analytics (what people do and whether it
succeeded) and the operational signals of a new server path. Failures are
already covered by error-handling.md (Logging, Crashes and Non-Fatals); this
doc does not repeat them. A project's own docs add its concrete SDK, event
catalog and dashboards; where they are stricter, they win.

## Scope

- Applies to every new or changed user-facing feature, flow, server endpoint
  and background job. The events are part of the feature, not an extra:
  "no features beyond what was asked" (coding-principles.md) does not drop
  them.
- Does not apply to internal tools, scripts, libraries, spikes, prototypes
  or tests.
- **No pipeline yet:** when the project has no analytics SDK or metrics
  stack, never add one, a vendor or a new data flow off the device. That
  choice is the owner's (cost, privacy, consent). List the events the
  feature would send in the final summary and propose the pipeline as the
  next task.

## What to Track

**Track only what answers a question about the feature. Every event names
the question it answers.**

- Minimum per feature: it was **shown or opened**, its main action was
  **completed**, and it **failed or was abandoned**, with the outcome class
  from error-handling.md (cancelled, expected, transient, permanent) as a
  property. A multi-step flow gets one event per step, so drop-off is
  visible.
- Server endpoint or job: one record per request or run with the operation,
  outcome class and duration, through the project's existing metrics or
  tracing; where there is none, one structured log line with those fields.
- No speculative events ("might be useful later"), and no event per tap or
  per render.

## Event Catalog

**Events are defined in code, in one place, so a misspelled or ill-typed
event cannot compile.**

- One catalog per platform: an enum or sum type with one case per event and
  typed properties. Call sites never pass a free-form name or a string
  dictionary.
- Use one naming convention per project (default: `object_action` in
  snake_case, e.g. `gift_credit_purchase_completed`).
- A new feature adds its events in the same change as the feature. Names are
  stable: never rename an event or reuse a name for a new meaning; add a new
  event and retire the old one.
- Send through one injectable tracker wrapper, never the SDK directly from
  feature code.

## When an Event Fires

- Fire a completion event only after the outcome is confirmed (the write
  succeeded, the server answered), never on the tap that started it.
- Fire each event once per occurrence: guard against re-renders, repeated
  `onAppear` or `useEffect` runs, retries and restored state.
- When the server decides the outcome (a payment, a grant, a moderation
  result), record the authoritative event on the server, from the confirmed
  result or webhook. A client-side event for it is supplementary.

## Privacy and Consent

- Event properties follow the public whitelist in error-handling.md
  (Logging): static text, enum-like codes, statuses, counts and ids that
  identify no one. Never user-typed text, contact details, precise location,
  health values, payment details or ids derived from them.
- Identify the user only by the pseudonymous id the pipeline already uses.
- Honour consent and platform rules (opt-out, App Tracking Transparency,
  GDPR consent): where consent is required, no event is sent before it is
  given.

## Failure and Testing

- A tracker failure never blocks, delays or changes the user's flow, and is
  not reported as a non-fatal: the SDK's own buffering and retry is enough.
  This is the one place a send may fail silently (Never Swallow Silently in
  error-handling.md).
- Debug builds, previews and tests send to a debug or no-op sink, never to
  production analytics.
- Tests use a fake tracker and assert, for the feature's main success and
  failure paths, that each event fired exactly once with the expected
  properties.
- The final summary lists the events and signals added or changed.
