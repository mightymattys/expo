#!/usr/bin/env bash
# Render a measured, human-recorded benchmark ledger. It never runs benchmark arms.
set -u

mode=arms
if [ "${1:-}" = --workers ]; then
  if [ "$#" -ne 2 ]; then
    printf '%s\n' 'bench: usage: scripts/bench.sh --workers <file>' >&2
    exit 1
  fi
  mode=workers
  shift
fi

ledger=${1:-}
if [ -n "$ledger" ]; then
  case $ledger in
    /*) ;;
    *) ledger="$(pwd)/$ledger" ;;
  esac
fi
cd "$(dirname "$0")/.."
prices=skills/receipts/references/prices.md
price_asof=$(sed -n 's/.*verified \([0-9][0-9-]*\).*/\1/p' "$prices" | head -1)

if [ -z "$ledger" ] || [ ! -f "$ledger" ]; then
  printf 'bench: ledger not found: %s\n' "${ledger:-<none>}" >&2
  exit 1
fi

# Validate the JSONL contract before rendering. A task can have one row for each
# arm, but cannot repeat an arm; an incomplete task is reported without a delta.
if [ "$mode" = arms ] && ! jq -s -e '
  all(.[];
    type == "object" and
    (.task | type == "string" and length > 0) and
    (.arm == "delegated" or .arm == "direct") and
    (.model | type == "string" and length > 0) and
    (.orchestrator | type == "string" and length > 0) and
    (.worker_tokens | type == "number" and floor == . and . >= 0) and
    (.arm != "direct" or .worker_tokens == 0) and
    (.arm != "direct" or .model == .orchestrator) and
    (.claude_tokens | type == "number" and floor == . and . >= 0) and
    (.verified | type == "boolean") and
    (.wallclock_s | type == "number" and floor == . and . >= 0)
  ) and
  ([.[] | [.task, .arm]] | group_by(.) | all(length == 1))
' "$ledger" >/dev/null; then
  printf '%s\n' 'bench: invalid JSONL schema, duplicate task/arm row, direct arm worker_tokens is not zero, or direct arm model differs from its orchestrator' >&2
  exit 1
fi

# The fifth Markdown-table column is the existing 50/50 API-list blend. Prices
# are deliberately extracted here rather than copied into the reporter.
price_rows=$(awk -F '|' '
  /^\|/ {
    model=$2; blend=$5
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", model)
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", blend)
    if (model != "Model" && model != "" && blend ~ /^[0-9]+([.][0-9]+)?$/) {
      print model "\t" blend
    }
  }
' "$prices")

python3 - "$ledger" "$price_rows" "$price_asof" "$mode" <<'PY'
import json
import sys
from collections import defaultdict
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

ledger_path, price_rows, price_asof, mode = sys.argv[1:5]
MILLION = Decimal("1000000")

prices = {}
for row in price_rows.splitlines():
    model, blend = row.split("\t", 1)
    try:
        prices[model] = Decimal(blend)
    except InvalidOperation:
        pass

def rounded_money(value):
    return value.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)

def money(value):
    return "~$" + str(rounded_money(value))


def api_cost(row):
    if row["model"] not in prices or row["orchestrator"] not in prices:
        return None
    return (
        Decimal(row["worker_tokens"]) * prices[row["model"]] / MILLION
        + Decimal(row["claude_tokens"]) * prices[row["orchestrator"]] / MILLION
    )


WORKERS = ("codex", "grok", "agy")
SHAPES = ("mechanical", "standard", "complex")


def load_worker_rows(source):
    def unique_keys(pairs):
        fields = {}
        for key, value in pairs:
            if key in fields:
                raise ValueError(f"duplicate JSON key {key!r}")
            fields[key] = value
        return fields

    def invalid_constant(value):
        raise ValueError(f"invalid JSON constant {value}")

    rows = {}
    task_shapes = {}
    for number, line in enumerate(source, 1):
        if not line.strip():
            continue
        try:
            row = json.loads(line, object_pairs_hook=unique_keys, parse_constant=invalid_constant)
            if not isinstance(row, dict):
                raise ValueError("expected an object")
            for name in ("task", "model", "orchestrator"):
                value = row.get(name)
                if not isinstance(value, str) or not value.strip():
                    raise ValueError(f"{name} must be a non-empty string")
                value.encode("utf-8")  # Reject escaped lone surrogates before rendering.
            if row.get("worker") not in WORKERS or row.get("shape") not in SHAPES:
                raise ValueError("unknown or missing worker or shape")
            for name in ("worker_tokens", "claude_tokens", "wallclock_s", "cache_read_tokens"):
                value = row.get(name, 0) if name == "cache_read_tokens" else row.get(name)
                if type(value) is not int or value < 0:
                    raise ValueError(f"{name} must be a non-negative integer")
            if type(row.get("verified")) is not bool:
                raise ValueError("verified must be a boolean")
            key = row["task"], row["worker"]
            if key in rows:
                raise ValueError("duplicate task/worker row")
            if task_shapes.setdefault(row["task"], row["shape"]) != row["shape"]:
                raise ValueError("task has more than one shape")
            rows[key] = row
        except ValueError as error:
            raise ValueError(f"line {number}: {error}") from error
    if not rows:
        raise ValueError("no worker rows")
    return rows, task_shapes


def long_grok(row):
    return row["model"].startswith("grok-") and (
        row["worker_tokens"] + row.get("cache_read_tokens", 0) >= 200_000
    )


def worker_money(cost, lower_bound):
    return money(cost) + (" (lower bound)" if lower_bound else "")


def render_workers(rows, task_shapes):
    from html import escape

    def cell(value):
        return escape(" ".join(value.splitlines())).replace("|", "&#124;")

    costs = {key: api_cost(row) for key, row in rows.items()}
    print("# expo worker benchmark")
    print()
    print(f"Price table as of: {price_asof}.")
    print()
    print("Results are observed on this measured task set (one run per task). "
          "Estimates use the API-list 50/50 blends on uncached input plus output.")
    print()
    print("| task | shape | worker | worker model | orchestrator | worker tokens | orchestration tokens | cache read tokens | ~cost | verified | wallclock |")
    print("| --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: | --- | ---: |")
    has_lower_bound = False
    for key, row in sorted(rows.items()):
        cost = costs[key]
        verified = row["verified"]
        if cost is None:
            cost_text = "UNPRICED (excluded)"
        elif not verified:
            cost_text = "failed (excluded)"
        else:
            lower_bound = long_grok(row)
            has_lower_bound |= lower_bound
            cost_text = worker_money(cost, lower_bound)
        cache = f'{row["cache_read_tokens"]:,}' if "cache_read_tokens" in row else "—"
        status = "yes" if verified else "failed"
        print(f'| {cell(row["task"])} | {row["shape"]} | {row["worker"]} | {cell(row["model"])} | '
              f'{cell(row["orchestrator"])} | {row["worker_tokens"]:,} | {row["claude_tokens"]:,} | '
              f'{cache} | {cost_text} | {status} | {row["wallclock_s"]:,}s |')

    print()
    if has_lower_bound:
        print("Grok costs marked (lower bound) use short-context rates. At 200,000 or more "
              "worker plus cache-read tokens per job, a request may have incurred higher "
              "long-context rates. See the [Grok pricing rule](../skills/receipts/references/prices.md).")
        print()
    print("## Shape summary")
    print()
    print("Cost and wallclock totals include verified, priced rows. Costs are rounded "
          "for display after calculation.")
    print()
    print("| shape | worker | verified tasks | ~total cost | total wallclock |")
    print("| --- | --- | ---: | ---: | ---: |")
    eligible = {}
    for shape in SHAPES:
        tasks = [task for task, task_shape in task_shapes.items() if task_shape == shape]
        if not tasks:
            continue
        eligible[shape] = []
        for worker in WORKERS:
            verified = [(task, worker) for task in tasks
                        if (task, worker) in rows and rows[task, worker]["verified"]]
            priced = [key for key in verified if costs[key] is not None]
            total_cost = sum((costs[key] for key in priced), Decimal(0))
            wallclock = sum(rows[key]["wallclock_s"] for key in priced)
            cost_text = worker_money(total_cost, any(long_grok(rows[key]) for key in priced))
            print(f"| {shape} | {worker} | {len(verified)}/{len(tasks)} | {cost_text} | {wallclock:,}s |")
            if worker != "codex" and len(priced) == len(tasks):
                eligible[shape].append((total_cost, worker))

    print()
    print("## Fallback eligibility")
    print()
    print("Codex is the default for every shape. Fallback workers need a verified, priced "
          "row for every task of the shape and are listed by estimated total cost.")
    print()
    print("| shape | eligible fallback workers |")
    print("| --- | --- |")
    for shape, choices in eligible.items():
        names = ", ".join(f"`{worker}`" for _, worker in sorted(choices))
        print(f"| {shape} | {names or 'none'} |")


if mode == "workers":
    try:
        with open(ledger_path, encoding="utf-8") as source:
            worker_rows, task_shapes = load_worker_rows(source)
    except (OSError, ValueError) as error:
        sys.exit(f"bench: invalid worker JSONL: {error}")
    render_workers(worker_rows, task_shapes)
    sys.exit(0)

with open(ledger_path, encoding="utf-8") as source:
    rows = [json.loads(line) for line in source if line.strip()]

def row_cost(row):
    # A model without a table row is unpriced even where its worker count is zero:
    # the input contract says the arm model itself must be priceable.
    cost = api_cost(row)
    if cost is None:
        return None
    # Orchestration is priced at the model that actually ran it, per row. Pricing every
    # arm at one reference orchestrator would inflate a direct arm that ran a cheaper
    # Claude - and the direct arm is what delegation is measured against, so that error
    # would flatter delegation.
    # Rounded to cents once, here. Every delta and total downstream is derived from
    # the same cent figures the table prints, so no two lines of the report can
    # disagree about the same number.
    return rounded_money(cost)

rows.sort(key=lambda r: (r["task"], 0 if r["arm"] == "delegated" else 1))
by_task = defaultdict(dict)
for row in rows:
    by_task[row["task"]][row["arm"]] = row

print("# expo benchmark report")
print()
print(f"Price table as of: {price_asof}.")
print()
print("Pricing is in API-list terms, using the 50/50 blend in `skills/receipts/references/prices.md`.")
print()
print("| task | arm | worker model | orchestrator | worker tokens | orchestration tokens | ~cost | verified | wallclock |")
print("| --- | --- | --- | --- | ---: | ---: | ---: | --- | ---: |")
for row in rows:
    cost = row_cost(row)
    if not row["verified"]:
        cost_text = "failed (excluded)"
        verified = "failed (excluded)"
    elif cost is None:
        cost_text = "UNPRICED (excluded from totals)"
        verified = "yes"
    else:
        cost_text = money(cost)
        verified = "yes"
    print(
        "| {task} | {arm} | {model} | {orch} | {worker:,} | {claude:,} | {cost} | {verified} | {wallclock:,}s |".format(
            task=row["task"], arm=row["arm"], model=row["model"],
            orch=row["orchestrator"], worker=row["worker_tokens"],
            claude=row["claude_tokens"], cost=cost_text,
            verified=verified, wallclock=row["wallclock_s"],
        )
    )

print()
print("## Measured deltas")
print()
compared = 0
totals = {"delegated": Decimal(0), "direct": Decimal(0)}
for task in sorted(by_task):
    arms = by_task[task]
    missing = [arm for arm in ("delegated", "direct") if arm not in arms]
    if missing:
        print(f"- {task}: no delta — missing {' and '.join(missing)} arm.")
        continue
    failed = [arm for arm in ("delegated", "direct") if not arms[arm]["verified"]]
    if failed:
        print(f"- {task}: no delta — {' and '.join(failed)} arm failed verification.")
        continue
    costs = {arm: row_cost(arms[arm]) for arm in ("delegated", "direct")}
    unpriced = [arm for arm, cost in costs.items() if cost is None]
    if unpriced:
        print(f"- {task}: no delta — {' and '.join(unpriced)} arm is unpriced.")
        continue
    delta = costs["direct"] - costs["delegated"]
    compared += 1
    totals["delegated"] += costs["delegated"]
    totals["direct"] += costs["direct"]
    relation = "delegated lower" if delta > 0 else "direct lower" if delta < 0 else "equal"
    print(f"- {task}: direct − delegated = {money(abs(delta))} ({relation}; observed difference on this measured task set).")

print()
delta_total = totals["direct"] - totals["delegated"]
if compared:
    relation = "delegated lower" if delta_total > 0 else "direct lower" if delta_total < 0 else "equal"
    delta_text = f"{money(abs(delta_total))} ({relation}; observed difference on this measured task set)"
else:
    delta_text = "n/a (no verified, priced task pairs)"
task_label = "task" if compared == 1 else "tasks"
print(
    f"**Aggregate:** {compared} {task_label} compared; delegated total {money(totals['delegated'])}; "
    f"direct total {money(totals['direct'])}; total observed delta (direct − delegated) {delta_text}."
)
PY
