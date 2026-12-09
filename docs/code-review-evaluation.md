# Code review cost/quality evaluation

Do not switch the default model or reduce OCR effort on benchmark scores alone.
The available code-review comparisons use other review harnesses, not this
version of OCR on our repositories. For example, [MacroscopeBench] reports
similar per-review costs for GPT-6.1 Terra and GPT-6.2 Sol at medium reasoning
despite Terra's lower token prices. The [OpenAI price list] is a unit-price
comparison, not a prediction of how many tokens either model will use here.

## Safety before a paid trial

1. Use a dedicated API project/key with a dollar-denominated spend limit and
   record the maximum total amount authorized for the experiment. OCR's
   `max_tokens_budget` is a soft per-run token limit and does not limit spend
   across runs or repositories.
2. Do not use a PR-triggered workflow for the experiment: it would publish
   duplicate findings and mutate review threads. Run from fixed checkout refs,
   save JSON results locally, and keep GitHub posting disabled.
3. Set the same OCR version, protocol (`openai-responses`), diff range, rules,
   background, OCR effort, reasoning configuration, concurrency, and token
   budget in both arms. Record failures and retries, including tokens spent
   before a failed run. Randomize which model runs first to reduce cache/order
   bias; record cache reads and writes rather than assuming equal cache hits.

## Paired pilot

Sample fixed revisions from
[app #27](https://github.com/wura-io/penhas-app/pull/27),
[backend #95](https://github.com/wura-io/penhas-backend-py/pull/95),
[backend #122](https://github.com/wura-io/penhas-backend-py/pull/122),
[backend #126](https://github.com/wura-io/penhas-backend-py/pull/126),
and [Karen #97](https://github.com/wura-io/karen-adv/pull/97). Use at least
one small, one medium, and one large review range. Record the exact base/head
SHAs, selected files (`ocr review --preview`), and any relevant rules before
each comparison. These five PRs are a qualitative pilot, not a statistically
powered sample or ground truth for all reported findings.

1. Compare `gpt-6.2-sol` (previous baseline) and `gpt-6.1-terra` (new default)
   while holding OCR `effort: medium` fixed. Leave model-level reasoning unset
   for both in the first pass; Terra defaults to medium model reasoning in the
   Responses API.
2. Have a person label each distinct finding as actionable and in-scope,
   incorrect, or uncertain, blind to model. Record severity and whether a
   high-impact bug was missed. Do not count repeated comments as new defects.
3. Measure completed selected-file coverage, billed dollars (ordinary input,
   cache reads, cache writes, output, long-context premiums and retries),
   human-confirmed medium/high bugs per dollar, and incorrect inline comments
   per PR. Record latency and provider errors separately.
4. Only after choosing a model, compare OCR `effort: low` (one round) against
   `medium` (two rounds) on the same frozen ranges. Evaluate model reasoning
   as a *third* variable. For the Responses API use
   `llm_extra_body: '{"reasoning":{"effort":"low"}}'` rather than setting
   `llm_reasoning_effort`, which the pinned action passes as a top-level
   `reasoning_effort` field. Run a disposable protocol check before paying
   for a full comparison with explicit reasoning.
5. Expand to more PR revisions (including clean/no-finding PRs and Dart,
   Python, and TypeScript) before changing the organization-wide default.
   Require no meaningful loss of confirmed high-impact findings, no increase
   in false-alarm burden, and sufficient completed coverage. Decide the
   dollar/quality threshold *before* examining the winner.

Do not treat a 429 with `rate_limit_exceeded` as a model-quality failure;
reduce concurrent requests and measure the impact in both arms. A 429 with
`api_key_spend_limit_exceeded` means the experiment has exhausted its key
budget and should stop.

[MacroscopeBench]: https://macroscope.com/benchmark
[OpenAI price list]: https://developers.openai.com/api/docs/pricing
