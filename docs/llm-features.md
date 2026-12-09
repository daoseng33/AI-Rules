# LLM Features

**A call to a language model is a dependency whose output is not fixed.
Prompts and model settings are code, evals are their tests, and a wrong or
missing answer is a failure the product is designed for.**

These rules cover product code that calls an LLM (a hosted API or a local
model): prompts, model choice and parameters, retrieval, tool use and the
code around them. They do not cover how an agent writes code. A project's own
docs add its concrete eval tool, paths, models and thresholds; where they are
stricter, they win. Failure classes, retry, timeouts, fallbacks and log
privacy follow error-handling.md; this doc adds only what is LLM-specific.

## Prompts and Settings Are Code

**Every prompt and model setting lives in one reviewed place, and a change to
it is a behavior change.**

- Keep each prompt in its own file or named constant, under version control,
  next to the feature that uses it. Never assemble one from fragments spread
  across call sites.
- The model id and every parameter (temperature, max output tokens, tools,
  output schema) sit in config beside the prompt, not inline at the call
  (Safe Value Access in coding-principles.md). Pin a fixed model version
  where the provider offers one, so the model cannot change underneath the
  evals.
- Changing a prompt, a model or a parameter goes in its own commit, runs the
  feature's evals (Evals below), and says in the final summary what changed
  and what the eval showed.
- Keep instructions apart from data. User text, retrieved documents and tool
  results go into marked slots (a separate message, a delimited block),
  never spliced into the instructions. Treat them as untrusted: they can
  carry prompt injection, so the model's output never grants permissions or
  triggers a side effect that the user's own request did not already allow.

## Structured Output

**Output that code consumes is a typed response, validated at the boundary
like any other external input.**

- When code reads the output, request structured output (the provider's
  schema mode or a tool call) and decode it into a type. Never parse free
  text with string matching when a schema can say it.
- Output that fails decoding, a refusal, and a response cut off at the token
  limit (check the stop reason) are expected conditions, classified and
  handled per error-handling.md. Never pass a half-parsed value on.
- Free text shown to the user is still checked for what must never reach
  them: an empty answer, a truncated one, or a refusal shown as if it were
  an answer.

## Evals

**An eval is the test of an LLM feature. No change to a prompt, model or
parameter ships without one.**

- Each LLM feature has an eval set and a runner in its project (Corrections
  Become Checks in AGENTS.md): input cases, and a grader for each case or a
  metric over the set. The runner and how cases are chosen (the case list,
  or the source, sample size and seed) are under version control. Case data
  that may not be committed, for its license or its size, is fetched and
  cached outside the repository.
- The eval sends the request the product sends, built by the product's own
  prompt code and model config, never a copy of the prompt that can drift
  from it.
- Grade with the strongest check that fits: code first (the schema decodes,
  a field equals, required text is present, forbidden text is absent); an
  LLM judge with a written rubric only for what code cannot judge, its model
  and prompt pinned like any other prompt; a person for the rest.
- Cover typical inputs, known hard cases, and hostile or odd inputs: prompt
  injection, off-topic, empty, very long, and each language the product
  supports.
- A bad output found anywhere (review, a user report, logs) becomes an eval
  case before the fix, and fails first, like a regression test. Redact user
  data from it first: user-typed text is private (Logging in
  error-handling.md).
- Judge a change by running the same set (same cases, same seed) before and
  after it, and report the result per case and overall: a pass rate where
  cases pass or fail, or the metric and its spread where the eval measures a
  quantity (a bias ratio, an error). A change that fixes one case and breaks
  others is not done.
- Outputs vary between runs, so the pass rule is fixed before the run and
  written beside the eval: the samples per case or runs per comparison, and
  either a pass-rate threshold or the band a metric may move against the
  baseline. Rerunning until it passes, lowering a threshold, widening a band
  or dropping a failing case weakens the check (Honest Checks in
  coding-principles.md), and the three-round limit applies
  (autonomous-execution.md).
- A live eval run, LLM-judge runs included, calls a paid API: Ask Before
  Calling in api-keys.md, with the case count, samples per case, models and
  a rough cost. Unit tests and CI never call the live API unless the project
  set that up on purpose.
- An existing feature without evals: when the task changes its prompt,
  model or parameters, first add cases that pin its current behavior, then
  make the change. Otherwise report the gap in the final summary and propose
  the eval set as the next task (Changing Existing Code in
  coding-principles.md).

## Tests Around the Model

**Code around the model is ordinary code with ordinary tests.**

- Prompt assembly, output decoding, routing, tool handling and fallbacks are
  unit-tested with a fake client that returns recorded responses: a good
  one, malformed output, a refusal, a truncated response, a timeout, a rate
  limit and a server error.
- Every failure the user can see has a test, as error-handling.md requires.

## Cost, Latency and Limits

**Every call has a known ceiling on time, tokens and spend.**

- Set a timeout and a max output token count on every call.
- A loop or agent that calls a model has a hard cap on steps and on spend,
  and says which cap stopped it.
- A change that adds or changes a call path states the expected tokens and
  cost per user action in its final summary.
- A user-facing call that can take seconds streams its output or shows
  progress. A stream that stops midway is a failure, not a short answer.
- Record per call: the feature, model, input and output tokens, latency and
  outcome class. Prompt and output text are user data: log them only where
  the project's rules allow it, and redact them per error-handling.md.

## Model Changes

**Switching a model or provider is the owner's decision, made on numbers.**

- Run the full eval set on the current and the proposed model and compare
  pass rate, cost and latency. Running it needs a yes (Evals above).
- Present the comparison and let the owner decide; log the decision per
  obsidian-vault.md.
- Never switch a model as a side effect of an unrelated task.
