# Rough price table - standard API list

OpenAI and Anthropic prices verified 2026-12-13.
Grok prices verified 2026-12-21.
Google prices verified 2026-12-21.

For receipt estimates only. Job logs report the worker's uncached input + output
combined, with no in/out split, so receipts price tokens at the 50/50 blend
column unless a real split is known. Every dollar figure derived from this table
carries a `~`. Update the numbers and the vendor-specific verification date together
when list prices move - the as-of date is part of the receipt's honesty. Receipts
already written carry whatever figures were current when they were written; correcting
this table does not retroactively correct them.

Every OpenAI figure in the five-column receipt-pricing table below is the **short-context** rate. The legacy gpt-6-astra model page states:
"Prompts with more than 272K input tokens are priced at 2x input and cache rates and
1.5x output for the full request" (https://developers.openai.com/api/docs/models/gpt-6-astra);
the gpt-6-sol and gpt-6.1-sol pages state the same 272K threshold verbatim
(https://developers.openai.com/api/docs/models/gpt-6-sol;
https://developers.openai.com/api/docs/models/gpt-6.1-sol).
The gpt-6.2-sol page states: "For requests with more than 272K input tokens, input and
cache rates double and output costs 1.5 times the short-context rate for the full request."
(https://developers.openai.com/api/docs/models/gpt-6.2-sol).
As of 2026-11-17 the pricing page lists the new models' short- and long-context rates
(https://developers.openai.com/api/docs/pricing); the gpt-6.2-astra and gpt-6.1-terra
pages also state the same threshold rule
(https://developers.openai.com/api/docs/models/gpt-6.2-astra;
https://developers.openai.com/api/docs/models/gpt-6.1-terra).
The long-context table retains the older models' rates from their own pages, using
2x input and 1.5x output above 272K input tokens (input/output per MTok):
https://developers.openai.com/api/docs/models/gpt-6-luna;
https://developers.openai.com/api/docs/models/gpt-5.6-sol;
https://developers.openai.com/api/docs/models/gpt-5.6-terra;
https://developers.openai.com/api/docs/models/gpt-5.6-luna.

For Grok 4.7, the pricing rule is "Requests whose prompt reaches 200k tokens are
billed at the higher rate for all tokens in the request." The Grok rates in both
tables and the short-context cached-input rate of $0.50 per MTok were verified
2026-12-21 (https://docs.grok.com/docs/models/grok-4.7;
https://docs.grok.com/docs/pricing;
current pricing page: https://docs.grok.com/developers/pricing). Receipts exclude
cache tokens from pricing, as with Codex.

For `gemini-4-hydrogen`, both tables use the same Standard paid-tier rates from
AI Studio and Global rates from Google Cloud, verified 2026-12-21. Neither page
lists a long-context tier for this model. AI Studio prices output
"including thinking tokens". agy's `output_tokens` already includes thinking, so use the
ledger's `tokens` basis and treat `thinking_tokens` as informational.
(https://aistudio.google.com/docs/pricing, https://cloud.google.com/vertex-ai/generative-ai/pricing)

| Model | In $/MTok | Out $/MTok |
|---|---|---|
| gpt-6.2-sol | 4.00 | 15.00 |
| gpt-6.2-astra | 16.00 | 60.00 |
| gpt-6.1-terra | 2.00 | 7.50 |
| gpt-6-astra | 20.00 | 75.00 |
| gpt-6.1-sol | 4.00 | 15.00 |
| gpt-6-sol | 4.00 | 15.00 |
| gpt-6-luna | 0.20 | 0.75 |
| gpt-5.6-sol | 10.00 | 45.00 |
| gpt-5.6-terra | 4.00 | 18.00 |
| gpt-5.6-luna | 0.40 | 1.80 |
| grok-4.7 | 4.00 | 12.00 |
| gemini-4-hydrogen | 1.50 | 7.50 |

The threshold is per request, and a run makes many. But the run's total is an upper bound
on any single request inside it, which settles most cases: **a run whose total token count
is below 272,000 cannot contain a request that crossed the threshold, so its short-context
pricing is exact.** Measured against this ledger, that covers 90% of OpenAI rows (188 of
208). For the remaining 10% - the large fire runs - the figure is a lower bound, since
only the requests that actually exceeded 272,000 input tokens are repriced, not the run.
Nothing on disk records which requests those were: the closing summary is a run total and
the banner does not say.

Say "lower bound" on a receipt when any single Codex job's total crosses 272,000, and
nothing extra below it. The bound is per job: a serve's jobs summing past 272,000 does not
trigger it. This is the one error direction that would flatter expo - an understated worker cost
overstates the equal-volume delta - which is why it is bounded here rather than left
unstated.

For a Grok 4.7 job, including the `grok-4.7-build` alias, use the job's
`tokens + cache_read_tokens + cache_write_tokens` as an upper bound on any
request's prompt. Below 200,000 prompt tokens, the short-context rates apply.
If the job sum reaches 200,000, label the short-context estimate a lower bound
with respect to long-context pricing. The job total cannot identify which
requests reached the threshold (https://docs.grok.com/developers/pricing,
verified 2026-12-21).

| Model | In $/MTok | Out $/MTok | 50/50 blend $/MTok | Source |
|---|---|---|---|---|
| gpt-5.6-sol | 5.00 | 30.00 | 17.50 | https://developers.openai.com/api/docs/models/gpt-5.6-sol; https://developers.openai.com/api/docs/pricing - list price after the promotion ($4/$20) ended on November 30, 2026; neither page mentions a promotion as of 2026-12-13 |
| gpt-daybreak-blue-latest | 5.00 | 30.00 | 17.50 | https://developers.openai.com/api/docs/pricing (price); mapping: https://developers.openai.com/api/docs/models/gpt-daybreak-blue-latest - alias of gpt-5.6-sol as of 2026-12-13, deprecated by OpenAI |
| gpt-6.2-sol | 2.00 | 10.00 | 6.00 | https://developers.openai.com/api/docs/models/gpt-6.2-sol - short-context rates; https://developers.openai.com/api/docs/pricing |
| gpt-6.2-astra | 8.00 | 40.00 | 24.00 | https://developers.openai.com/api/docs/models/gpt-6.2-astra - short-context rates; https://developers.openai.com/api/docs/pricing |
| gpt-6.1-terra | 1.00 | 5.00 | 3.00 | https://developers.openai.com/api/docs/models/gpt-6.1-terra - short-context rates; https://developers.openai.com/api/docs/pricing |
| gpt-6.1-sol | 2.00 | 10.00 | 6.00 | https://developers.openai.com/api/docs/models/gpt-6.1-sol - short-context rates |
| gpt-6-sol | 2.00 | 10.00 | 6.00 | https://developers.openai.com/api/docs/models/gpt-6-sol - short-context rates |
| gpt-6-luna | 0.10 | 0.50 | 0.30 | https://developers.openai.com/api/docs/pricing - short-context rates |
| gpt-6-astra | 10.00 | 50.00 | 30.00 | https://developers.openai.com/api/docs/models/gpt-6-astra - short-context rates; in the Codex model list as of 2026-09-07 |
| gpt-5.6-cyber | 12.50 | 75.00 | 43.75 | https://developers.openai.com/api/docs/models/gpt-5.6-cyber |
| gpt-daybreak-red-latest | 12.50 | 75.00 | 43.75 | https://developers.openai.com/api/docs/models/gpt-5.6-cyber (price); mapping: https://developers.openai.com/api/docs/models/gpt-daybreak-red-latest - alias of gpt-5.6-cyber as of 2026-12-13, deprecated by OpenAI |
| gpt-5.6-terra | 2.00 | 12.00 | 7.00 | https://developers.openai.com/api/docs/models/gpt-5.6-terra |
| gpt-5.6-luna | 0.20 | 1.20 | 0.70 | https://developers.openai.com/api/docs/models/gpt-5.6-luna |
| grok-4.7 | 2.00 | 6.00 | 4.00 | https://docs.grok.com/docs/models/grok-4.7; https://docs.grok.com/docs/pricing; https://docs.grok.com/developers/pricing - short-context rates verified 2026-12-21 |
| grok-4.7-build | 2.00 | 6.00 | 4.00 | https://docs.grok.com/docs/models/grok-4.7 (price); mapping: [Grok clean capture](../../../scripts/fixtures/ledger-grok-clean.stream) - alias of grok-4.7 as of 2026-12-21 (`init.model` is `grok-4.7` and the result's `modelUsage` key is `grok-4.7-build`). https://docs.grok.com/developers/pricing lists no `grok-4.7-build` model ID. The captured run was billed through the user's Grok plan (OAuth), so this is an API-list estimate. |
| gemini-4-hydrogen | 1.50 | 7.50 | 4.50 | https://aistudio.google.com/docs/pricing (Standard paid tier), https://cloud.google.com/vertex-ai/generative-ai/pricing (Global), verified 2026-12-21 |
| gemini-4-hydrogen-high | 1.50 | 7.50 | 4.50 | https://aistudio.google.com/docs/pricing (price), alias of gemini-4-hydrogen as of 2026-12-21 |
| gemini-4-hydrogen-medium | 1.50 | 7.50 | 4.50 | https://aistudio.google.com/docs/pricing (price), alias of gemini-4-hydrogen as of 2026-12-21 |
| claude-fable-5 | 10.00 | 50.00 | 30.00 | https://platform.claude.com/docs/en/about-claude/pricing |
| claude-fable-5-1 | 10.00 | 50.00 | 30.00 | https://platform.claude.com/docs/en/about-claude/pricing - same blend as Fable 5; its cheaper cache-read multiplier does not affect a 50/50 in/out blend |
| claude-opus-5-6 | 4.00 | 20.00 | 12.00 | https://platform.claude.com/docs/en/models/opus-5-6/overview - verified 2026-12-22 |
| claude-opus-5-5 | 4.00 | 20.00 | 12.00 | https://platform.claude.com/docs/en/about-claude/pricing - previous chef; kept because it appears as `orchestrator` on existing ledger rows |
| claude-opus-5 | 5.00 | 25.00 | 15.00 | https://platform.claude.com/docs/en/about-claude/pricing - legacy but still served; kept because it orchestrates and appears as `orchestrator` on existing ledger rows |

The [agy capture](../../../scripts/fixtures/ledger-agy-clean.stream) records
`init.model` as `gemini-4-hydrogen-high`. The [P0 results](../../../docs/plans/multi-worker.md#p0-results-so-far-2026-12-21)
record both effort-suffixed IDs in `agy models`. Google prices them under the
base model `gemini-4-hydrogen`. (https://aistudio.google.com/docs/pricing,
https://cloud.google.com/vertex-ai/generative-ai/pricing, verified 2026-12-21)

Only models the kitchen actually runs, plus known banner aliases whose logged names
need receipt pricing, belong in this table (GPT-6 tiers as workers, Opus 5.6 as the
orchestrator whose own tokens a receipt prices, Fable 5 as the deliberately
conservative reference blend that keeps the equal-volume delta a floor, and Opus 5.5 and 5
because existing ledger rows name them as orchestrator). `gpt-6.1-terra` is priced only
so a receipt that meets the name is not UNPRICED; it is not a route.
Claude Fable 5.2's $8/$40 was considered and deliberately does not move the $30 Fable
reference blend: Fable 5 and 5.1 are still served at $30, the reference is the most
expensive orchestrator the kitchen can run, and lowering it would inflate the
equal-volume delta - the error direction that flatters expo
(https://platform.claude.com/docs/en/about-claude/pricing).
The `gpt-6.1-sol`, `gpt-6-sol` and `gpt-6-astra` rows remain because existing ledger
rows name them. The GPT-5.6 rows outlive
their routes on purpose: `gpt-daybreak-blue-latest`
aliases `gpt-5.6-sol`, and the checked-in benchmark measured terra and luna, so
dropping them would make committed evidence unpriceable. Otherwise a
retired generation is a stale row waiting to misprice something. An alias row's Source
is a dated mapping, not a claim that the alias is a fixed model: it can be repointed.
The pricing page stopped naming the Daybreak aliases; each alias's own model page
states its target and its deprecation, so that page is the mapping's source.
Subscription runs (the ChatGPT plan for the worker, the Claude plan for the
orchestrator) have $0 marginal cost - receipts therefore always say "API-list terms",
never "you paid". The only derived figure
a receipt may carry is the measured equal-volume delta, labeled "(floor)", dollars
only, computed purely from measured tokens and this table's blends - never a
cross-model multiple or a claim presented as a bound.
