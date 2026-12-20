#!/usr/bin/env python3
"""Choose the Dependabot pull requests base-image-sync should finish.

Usage: select-base-image-prs.py <candidates.json> <repository> <list path>

<candidates.json> is a JSON array, one object per open pull request:
  {"number": 39, "pr": <GET /pulls/N>, "files": [...], "authors": [...],
   "behind_by": 0}
(base-image-sync.yml builds it with the GitHub API; nothing of the pull
request is run.) Prints the numbers to finish as a JSON array on stdout and one
line per skipped pull request, with the reason, on stderr.

A pull request is finished only when it is still exactly what Dependabot
opened: an open pull request by dependabot[bot] from a branch of this
repository into main, under dependabot/docker/ci/base-images/, changing only
the list, every commit by Dependabot, and not behind main. A pull request
labelled base-image:needs-decision waits for the owner and is not touched
again (so the daily run does not comment on it every day). plan in
base-image-sync-pr.yml checks all of this once more before anything is copied.
"""
import json
import re
import sys

NEEDS_DECISION = "base-image:needs-decision"
BRANCH = re.compile(r"dependabot/docker/ci/base-images/[A-Za-z0-9._/-]+")


def reason(c, repo, list_path):
    p = c["pr"]
    if p.get("state") != "open":
        return "not open"
    if p["user"]["login"] != "dependabot[bot]":
        return "not opened by Dependabot"
    if (p["head"].get("repo") or {}).get("full_name") != repo:
        return "branch of another repository"
    if p["base"]["ref"] != "main":
        return "not into main"
    if not BRANCH.fullmatch(p["head"]["ref"]):
        return "not a base-image branch"
    if NEEDS_DECISION in {label["name"] for label in p.get("labels", [])}:
        return "outside the policy, waits for the owner (" + NEEDS_DECISION + ")"
    if c["files"] != [list_path] or any(a != "dependabot[bot]" for a in c["authors"]):
        return "already synchronised or edited by hand"
    if c["behind_by"] != 0:
        return "behind main: waits for Dependabot to rebase (or comment '@dependabot rebase')"
    return None


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    path, repo, list_path = sys.argv[1:]
    chosen = []
    for c in sorted(json.load(open(path)), key=lambda c: c["number"]):
        why = reason(c, repo, list_path)
        if why:
            print(f"#{c['number']}: skipped: {why}", file=sys.stderr)
        else:
            chosen.append(c["number"])
    print(json.dumps(chosen))


if __name__ == "__main__":
    main()
