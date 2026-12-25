#!/usr/bin/env python3
"""在 github.com 直连被墙时，用 GitHub REST API 把本地提交推到远端（逐提交重放）。"""
import base64
import json
import subprocess
import sys
import urllib.request

REPO = "iwinkers/shijing"
BRANCH = "main"


def token() -> str:
    out = subprocess.run(
        "printf 'protocol=https\\nhost=github.com\\n\\n' | git credential fill",
        shell=True, capture_output=True, text=True, cwd=sys.argv[1]).stdout
    for line in out.splitlines():
        if line.startswith("password="):
            return line.split("=", 1)[1]
    raise SystemExit("拿不到 GitHub 凭据")


def api(tok, method, path, payload=None):
    url = f"https://api.github.com/repos/{REPO}{path}"
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {tok}")
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.loads(resp.read())


def git(repo, *args):
    return subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, check=True).stdout


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--localbase=")]
    localbase = next((a.split("=", 1)[1] for a in sys.argv[1:] if a.startswith("--localbase=")), None)
    repo, base = args[0], args[1]
    commits = args[2:]
    tok = token()
    head = api(tok, "GET", f"/git/ref/heads/{BRANCH}")["object"]["sha"]
    if head != base:
        raise SystemExit(f"远端 {BRANCH} 已到 {head}，不是预期的 {base}，先 fetch 再说")
    parent = base
    local_parent = localbase or base
    tree = api(tok, "GET", f"/git/commits/{base}")["tree"]["sha"]

    for c in commits:
        msg = git(repo, "log", "-1", "--format=%B", c).rstrip() + "\n"
        an, ae, ad = git(repo, "log", "-1", "--format=%an%n%ae%n%aI", c).strip().split("\n")
        changes = [l.split("\t") for l in git(repo, "diff", "--name-status", f"{local_parent}", c).strip().splitlines() if l]
        items = []
        for status, path in changes:
            if status.startswith("D"):
                items.append({"path": path, "mode": "100644", "type": "blob", "sha": None})
                continue
            content = subprocess.run(["git", "show", f"{c}:{path}"], cwd=repo, capture_output=True, check=True).stdout
            mode = git(repo, "ls-tree", c, path).split()[0]
            blob = api(tok, "POST", "/git/blobs",
                       {"content": base64.b64encode(content).decode(), "encoding": "base64"})
            items.append({"path": path, "mode": mode, "type": "blob", "sha": blob["sha"]})
        tree = api(tok, "POST", "/git/trees", {"base_tree": tree, "tree": items})["sha"]
        commit = api(tok, "POST", "/git/commits", {
            "message": msg, "tree": tree, "parents": [parent],
            "author": {"name": an, "email": ae, "date": ad},
            "committer": {"name": an, "email": ae, "date": ad},
        })
        print(f"✓ {commit['sha'][:7]} {msg.splitlines()[0][:50]}")
        parent = commit["sha"]
        local_parent = c

    api(tok, "PATCH", f"/git/refs/heads/{BRANCH}", {"sha": parent, "force": False})
    print(f"已更新 {BRANCH} → {parent[:7]}")


if __name__ == "__main__":
    main()