#!/usr/bin/env python3
"""把「中国队赛程」网页版的最新数据抓下来，更新市井的体育数据。

用法：
    python3 tools/update_sport.py            # 抓线上网页版，写 data/sport.json + Resources/data/data.json
    python3 tools/update_sport.py --push     # 抓完顺手提交并推送（线上所有已装机器的体育栏目下次刷新即更新）

原理：网页版把数据写成一组 JS 常量（const RAW_DATA = [...] 等），这里按括号配对把每个
字面量切出来，交给 node 求值转成 JSON，再和现有数据合并（网页版缺的键沿用旧值）。
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request

SITE = "https://4kqhmdv8xdwku.doubao.link/app/app_17fxfq8qb60/"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGETS = [os.path.join(ROOT, "data", "sport.json"),
           os.path.join(ROOT, "Resources", "data", "data.json")]
# App 端（SportModels.DataStore）真正会解码的键，其余是网页版的界面常量，不收
KEEP = ["RAW_DATA", "NEWS", "PP_CAL", "PP_RANKS", "PP_RANK_ASOF", "PP_GROUPS",
        "SQUADS", "RANKS", "YANG_SCHED", "YANG_PHOTO", "BOXSCORES", "BOXPM",
        "FLAGS", "FLAG_ALIAS", "CN_FLAG", "RES", "CAT"]


def fetch_html(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (Macintosh)"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return resp.read().decode("utf-8", errors="replace")


def find_literals(html: str) -> dict:
    """按源码顺序取出所有 `const NAME = [ ... ]` / `{ ... }` 字面量"""
    out = {}
    for m in re.finditer(r"(?:const|let|var)\s+([A-Z][A-Z0-9_]*)\s*=\s*", html):
        name, i = m.group(1), m.end()
        if i >= len(html):
            continue
        if html[i] in "'\"":
            # 字符串常量（如内联 SVG 图标），整段字符串原样取出来
            quote, j = html[i], i + 1
            while j < len(html):
                if html[j] == "\\":
                    j += 2
                    continue
                if html[j] == quote:
                    j += 1
                    break
                j += 1
            if name not in out:
                out[name] = html[i:j]
            continue
        if html[i] not in "[{":
            continue
        open_ch = html[i]
        close_ch = "]" if open_ch == "[" else "}"
        depth, j, quote, esc = 0, i, None, False
        while j < len(html):
            c = html[j]
            if quote:
                if esc:
                    esc = False
                elif c == "\\":
                    esc = True
                elif c == quote:
                    quote = None
            else:
                if c in "\"'":
                    quote = c
                elif c == open_ch:
                    depth += 1
                elif c == close_ch:
                    depth -= 1
                    if depth == 0:
                        j += 1
                        break
            j += 1
        if name not in out and j - i > 2:
            out[name] = html[i:j]
    return out


def literals_to_json(literals: dict) -> dict:
    """在 node 里按源码顺序求值（后面的常量会引用前面的），转成 JSON"""
    with tempfile.TemporaryDirectory() as tmp:
        body = "\n".join(f"var {k} = ({v});" for k, v in literals.items())
        names = list(literals)
        dump = "{\n" + ",\n".join(f'{json.dumps(k)}: typeof {k} !== "undefined" ? {k} : null' for k in names) + "\n}"
        script = body + "\n;process.stdout.write(JSON.stringify(" + dump + "));"
        js = os.path.join(tmp, "e.js")
        open(js, "w", encoding="utf-8").write(script)
        res = subprocess.run(["node", js], capture_output=True, text=True)
        if res.returncode != 0:
            raise SystemExit("node 求值失败：" + res.stderr[:400])
        return json.loads(res.stdout)


def newest_news_date(data: dict) -> str:
    dates = [n.get("date") for n in data.get("NEWS") or [] if isinstance(n, dict) and n.get("date")]
    return max(dates) if dates else ""


def main() -> None:
    existing = {}
    for p in TARGETS:
        if os.path.exists(p):
            with open(p, encoding="utf-8") as f:
                existing = json.load(f)
            break

    html = fetch_html(SITE)
    live = literals_to_json(find_literals(html))
    live = {k: v for k, v in live.items() if v is not None}

    # 只保留 App 会用的键；网页版新增的界面常量一律不写进数据文件
    merged = {k: existing.get(k) for k in KEEP if k in existing}
    for k in KEEP:
        if k in live:
            merged[k] = live[k]

    old_date, new_date = newest_news_date(existing), newest_news_date(merged)
    print(f"网页版最新体育消息：{new_date or '未知'}；现有数据：{old_date or '未知'}；键数 {len(merged)}")

    for p in TARGETS:
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            json.dump(merged, f, ensure_ascii=False, separators=(",", ":"))
        print("已写入", os.path.relpath(p, ROOT))

    if "--push" in sys.argv:
        subprocess.run(["git", "add", "data/sport.json", "Resources/data/data.json"], cwd=ROOT, check=True)
        subprocess.run(["git", "commit", "-m", f"data: 体育数据更新至 {new_date or '最新'}"], cwd=ROOT, check=False)
        subprocess.run(["git", "push"], cwd=ROOT, check=True)
        print("已提交并推送，线上客户端下次刷新即生效")


if __name__ == "__main__":
    main()