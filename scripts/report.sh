#!/usr/bin/env bash
# A report from the recorded results (WORK/results/*.json): branch and commit,
# every check with passed/failed tests and its duration, logs and artifacts,
# files changed against origin/main, the tail of failed logs, the next step
# from docs/current-task.md. Written to WORK/reports/; not committed.
#
#   scripts/report.sh [--all]   (default: the results since the last check-all
#                                start, or of the last 12 hours)
source "$(dirname "$0")/lib.sh"

since=$(( $(date +%s) - 12 * 3600 ))
[[ -f $WORK/run.started ]] && since=$(cat "$WORK/run.started")
[[ ${1:-} == --all ]] && since=0
mkdir -p "$WORK/reports"
branch=$(git -C "$ROOT" branch --show-current)
sha=$(git -C "$ROOT" rev-parse --short HEAD)
file=$WORK/reports/$(date +%Y%m%d-%H%M)-${branch//\//-}-$sha.md

python3 - "$WORK/results" "$since" "$ROOT" "$branch" "$sha" >"$file" <<'PY'
import glob, json, os, subprocess, sys, time
results, since, root, branch, sha = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]
rows = []
for f in glob.glob(os.path.join(results, "*.json")):
    r = json.load(open(f))
    if r.get("started", 0) >= since:
        rows.append(r)
rows.sort(key=lambda r: r["started"])
git = lambda *a: subprocess.run(["git", "-C", root, *a], capture_output=True, text=True).stdout.strip()
dirty = git("status", "--short", "--untracked-files=no")
print(f"# Отчёт проверки: {branch} @ {sha}\n")
print(f"- Коммит: `{git('log', '-1', '--format=%h %s')}`" + (" (есть незакоммиченные изменения)" if dirty else ""))
print(f"- Время: {time.strftime('%d.%m.%Y %H:%M')}")
total = sum(r.get("seconds", 0) for r in rows)
span = (max(r["started"] + r.get("seconds", 0) for r in rows) - rows[0]["started"]) if rows else 0
fails = [r for r in rows if r.get("exit")]
print(f"- Итог: {'**ошибки: ' + str(len(fails)) + '**' if fails else 'все проверки прошли'}; шагов {len(rows)}; "
      f"по часам {span // 60} мин {span % 60} с (сумма шагов {total // 60} мин {total % 60} с, часть шла параллельно)\n")
print("| Проверка | Результат | Тесты: прошли / упали | Время | Журнал |\n|---|---|---|---|---|")
for r in rows:
    if "skipped" in r:
        print(f"| {r['step']} | пропущено: {r['skipped']} | — | — | — |"); continue
    res = "✔" if r["exit"] == 0 else f"✘ (код {r['exit']})"
    tests = f"{r['passed']} / {r['failed']}" if r.get("passed") or r.get("failed") else "—"
    print(f"| {r['step']} | {res} | {tests} | {r['seconds'] // 60}:{r['seconds'] % 60:02d} | `{r['log']}` |")
arts = sorted({r["artifacts"] for r in rows if r.get("artifacts")})
if arts:
    print("\n## Артефакты\n"); [print(f"- `{a}`") for a in arts]
if fails:
    print("\n## Ошибки\n")
    for r in fails:
        tail = open(r["log"], errors="replace").read().splitlines()[-20:]
        print(f"### {r['step']}\n\n```\n" + "\n".join(tail) + "\n```")
base = git("merge-base", "origin/main", "HEAD")
print("\n## Изменённые файлы (относительно origin/main)\n\n```\n" + git("diff", "--stat", base) + "\n```")
print("\n## Коммиты ветки\n\n```\n" + git("log", "--oneline", f"{base}..HEAD") + "\n```")
task = os.path.join(root, "docs", "current-task.md")
if os.path.exists(task):
    lines = open(task).read().splitlines()
    nxt = [l for l in lines if "Следующий шаг" in l][:1]
    if nxt:
        print("\n## Следующий шаг (docs/current-task.md)\n\n" + nxt[0])
PY
log "report: $file"
echo "$file"
