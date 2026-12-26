#!/usr/bin/env python3
"""从「中国队赛程」网页 HTML 里抽出体育数据，生成 App「市井」用的 data/sport.json。

用法：
    python3 tools/build_sport_json.py <赛程HTML路径> [输出路径，默认 data/sport.json]

原理：网页把数据写成 `const RAW_DATA = [...]`、`const NEWS = [...]` 这类字面量。
这里按名字定位每个字面量，做「字符串/注释/括号感知」的配对扫描切出来，
再交给 node 求值（只求值数据字面量，不执行页面逻辑），最后合成一份 JSON。
"""
import json
import re
import subprocess
import sys

NAMES = [
    "RAW_DATA", "NEWS", "PP_CAL", "PP_RANKS", "PP_RANK_ASOF", "PP_GROUPS",
    "SQUADS", "RANKS", "YANG_SCHED", "BOXSCORES", "BOXPM",
    "CN_FLAG", "FLAGS", "FLAG_ALIAS", "YANG_PHOTO", "RES", "CAT",
]


def extract_literal(src, name):
    """取出 `const NAME = <literal>` 里 <literal> 的原文。"""
    m = re.search(r"(?:^|\n)\s*(?:const|let|var)\s+" + re.escape(name) + r"\s*=\s*", src)
    if not m:
        return None
    i = m.end()
    start = i
    depth = 0
    quote = None
    while i < len(src):
        c = src[i]
        if quote:
            if c == "\\":
                i += 2
                continue
            if c == quote:
                quote = None
            i += 1
            continue
        if c in "'\"`":
            quote = c
            i += 1
            continue
        if c == "/" and i + 1 < len(src) and src[i + 1] == "/":
            j = src.find("\n", i)
            i = len(src) if j < 0 else j + 1
            continue
        if c == "/" and i + 1 < len(src) and src[i + 1] == "*":
            j = src.find("*/", i + 2)
            i = len(src) if j < 0 else j + 2
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
            if depth == 0:
                return src[start:i + 1].strip()
        elif depth == 0 and c in ";\n":
            # 标量（字符串/数字/布尔）在分号或换行结束
            return src[start:i].strip()
        i += 1
    return None


def eval_js(literal, env=None):
    """用 node 求值一个 JS 字面量，返回 Python 对象。

    页面里的数据字面量会引用同文件里的小常量（如 PP_ICON_ONE），
    所以用 `with(env)` 把这些已解析出来的常量注入进去。
    """
    payload = json.dumps({"lit": literal, "env": env or {}}, ensure_ascii=False)
    js = (
        'const p=JSON.parse(require("fs").readFileSync(0,"utf8"));'
        'const env=new Proxy(p.env,{has:()=>true,get:(t,k)=>(k in t?t[k]:"")});'
        'let v;try{v=new Function("env","with(env){return ("+p.lit+");}")(env);}'
        'catch(e){console.error(String(e));process.exit(3);}'
        'process.stdout.write(JSON.stringify(v===undefined?null:v));'
    )
    out = subprocess.run(["node", "-e", js], input=payload.encode(), capture_output=True, check=False)
    if out.returncode != 0:
        raise SystemExit("node 求值失败：" + out.stderr.decode()[:300])
    return json.loads(out.stdout.decode())


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    html_path = sys.argv[1]
    out_path = sys.argv[2] if len(sys.argv) > 2 else "data/sport.json"

    src = open(html_path, encoding="utf-8").read()

    # 先把这个文件里所有顶层 const 的字面量切出来（数据字面量会互相引用，
    # 例如 YANG_SCHED 里的 box: BOX_PHX，所以要按依赖逐轮求值）
    literals = {}
    for name in re.findall(r"(?:^|\n)\s*const\s+([A-Za-z_$][\w$]*)\s*=", src):
        if name in literals:
            continue
        literal = extract_literal(src, name)
        if literal:
            literals[name] = literal

    env = {}
    for _ in range(6):
        pending = [n for n in literals if n not in env]
        if not pending:
            break
        progressed = False
        for name in pending:
            try:
                env[name] = eval_js(literals[name], env)
            except SystemExit:
                continue
            progressed = True
        if not progressed:
            break

    data = {}
    missing = []
    for name in NAMES:
        if name in env:
            data[name] = env[name]
        else:
            missing.append(name)

    news = data.get("NEWS") or []
    dates = sorted({n.get("date", "") for n in news if isinstance(n, dict) and n.get("date")})
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))

    print(f"写入 {out_path}")
    print(f"NEWS {len(news)} 条，最新 {dates[-1] if dates else '无'}；RAW_DATA {len(data.get('RAW_DATA') or [])} 条")
    if missing:
        print("未找到的字段：" + ", ".join(missing))


if __name__ == "__main__":
    main()