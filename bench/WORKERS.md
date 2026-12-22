# expo worker benchmark

Price table as of: 2026-12-13.

Results are observed on this measured task set (one run per task). Estimates use the API-list 50/50 blends on uncached input plus output.

| task | shape | worker | worker model | orchestrator | worker tokens | orchestration tokens | cache read tokens | ~cost | verified | wallclock |
| --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: | --- | ---: |
| 01-cents-precision | standard | agy | gemini-4-hydrogen-high | claude-opus-5-5 | 49,108 | 596 | 200,465 | ~$0.23 | yes | 128s |
| 01-cents-precision | standard | codex | gpt-6.2-sol | claude-opus-5-5 | 37,703 | 2,230 | — | ~$0.25 | yes | 62s |
| 01-cents-precision | standard | grok | grok-4.7-build | claude-opus-5-5 | 69,341 | 907 | 179,200 | ~$0.29 (lower bound) | yes | 302s |
| 02-reject-nonfinite | standard | agy | gemini-4-hydrogen-high | claude-opus-5-5 | 33,085 | 576 | 86,988 | ~$0.16 | yes | 26s |
| 02-reject-nonfinite | standard | codex | gpt-6.2-sol | claude-opus-5-5 | 13,197 | 1,090 | — | ~$0.09 | yes | 38s |
| 02-reject-nonfinite | standard | grok | grok-4.7-build | claude-opus-5-5 | 22,772 | 1,189 | 139,392 | ~$0.11 | yes | 58s |
| 03-rename-label | mechanical | agy | gemini-4-hydrogen-medium | claude-opus-5-5 | 25,832 | 1,436 | 57,360 | ~$0.13 | yes | 31s |
| 03-rename-label | mechanical | codex | gpt-6-luna | claude-opus-5-5 | 30,861 | 1,258 | — | ~$0.02 | yes | 29s |
| 03-rename-label | mechanical | grok | grok-4.7-build | claude-opus-5-5 | 24,520 | 1,000 | 102,400 | ~$0.11 | yes | 23s |
| 04-reporting-cli | complex | agy | gemini-4-hydrogen-high | claude-opus-5-5 | 80,746 | 1,329 | 202,780 | ~$0.38 | yes | 154s |
| 04-reporting-cli | complex | codex | gpt-6.2-sol | claude-opus-5-5 | 37,552 | 1,447 | — | ~$0.24 | yes | 129s |
| 04-reporting-cli | complex | grok | grok-4.7-build | claude-opus-5-5 | 104,816 | 1,438 | 438,528 | ~$0.44 (lower bound) | yes | 517s |

Grok costs marked (lower bound) use short-context rates. At 200,000 or more worker plus cache-read tokens per job, a request may have incurred higher long-context rates. See the [Grok pricing rule](../skills/receipts/references/prices.md).

## Shape summary

Cost and wallclock totals include verified, priced rows. Costs are rounded for display after calculation.

| shape | worker | verified tasks | ~total cost | total wallclock |
| --- | --- | ---: | ---: | ---: |
| mechanical | codex | 1/1 | ~$0.02 | 29s |
| mechanical | grok | 1/1 | ~$0.11 | 23s |
| mechanical | agy | 1/1 | ~$0.13 | 31s |
| standard | codex | 2/2 | ~$0.35 | 100s |
| standard | grok | 2/2 | ~$0.39 (lower bound) | 360s |
| standard | agy | 2/2 | ~$0.38 | 154s |
| complex | codex | 1/1 | ~$0.24 | 129s |
| complex | grok | 1/1 | ~$0.44 (lower bound) | 517s |
| complex | agy | 1/1 | ~$0.38 | 154s |

## Fallback eligibility

Codex is the default for every shape. Fallback workers need a verified, priced row for every task of the shape and are listed by estimated total cost.

| shape | eligible fallback workers |
| --- | --- |
| mechanical | `grok`, `agy` |
| standard | `agy`, `grok` |
| complex | `agy`, `grok` |
