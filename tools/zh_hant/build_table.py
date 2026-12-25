"""产生简体转台湾繁体的对照表。游戏运行时只读结果，不需要 OpenCC。

做什么：扫描 assets/、game/ 的中文字符串，用 OpenCC s2tw 产生
    assets/resources/Localization/zh_hant.json   词组表加单字表
    tests/fixtures/zh_hant_cases.json            原文与预期结果，供单元自检逐条比对
用法（项目根目录，需要 Python 3 和 pip install opencc）：
    python tools/zh_hant/build_table.py          重新产生
    python tools/zh_hant/build_table.py --check  只检查是否过期，过期时返回 1。合并上游后先运行它
    python tools/zh_hant/build_table.py --list   列出每个会改变的名称，供人工校对
对照与限制：
    - 不含人工覆写时，本脚本的算法必须与 OpenCC 逐条相同，否则中止。
    - 词组只收项目里出现过的。拼接后才形成的词会按单字转换。
    - 人工覆写写在 overrides.json 的 phrases，只收等长的词，而且必须在项目里出现过。
    - 人名、物品名套进句子时，可能和前后的字凑成别的词，例如「使用」接「于禁」。这类写在 composed。
"""
import argparse
import json
import re
import subprocess
import sys
import tempfile
from importlib.metadata import version
from pathlib import Path

import opencc

ROOT = Path(__file__).resolve().parents[2]
TABLE = ROOT / "assets/resources/Localization/zh_hant.json"
CASES = ROOT / "tests/fixtures/zh_hant_cases.json"
OVERRIDES = Path(__file__).with_name("overrides.json")
HAN = re.compile(r"[\u3400-\u9fff]")
# 换行与续行缩进只影响排版，转换时跳过，完成后放回原位。game/ui/display_text.gd 用同一规则。
BREAK = re.compile(r"\n[ \u3000]*")


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def walk(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for key, child in value.items():
            yield key
            yield from walk(child)
    elif isinstance(value, list):
        for child in value:
            yield from walk(child)


def literals(path):
    text = path.read_text(encoding="utf-8-sig")
    if path.suffix == ".gd":
        text = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
        pattern = r'"((?:[^"\\\n]|\\.)*)"'
    else:
        pattern = r'"((?:[^"\\]|\\.)*)"'  # 场景里的多行文字直接换行
    escapes = {"n": "\n", "f": "\f", "t": "\t", "r": "\r"}
    for match in re.finditer(pattern, text, re.S):
        yield re.sub(r"\\(.)", lambda m: escapes.get(m[1], m[1]), match[1], flags=re.S)


def opening_pages():
    """开场介绍每个字存成 ROM 编号，要还原成整页。"""
    glyphs = {g["romCode"]: chr(g["unicode"])
              for g in read_json(ROOT / "assets/resources/Localization/reference_zh.json")["glyphs"]}
    pages = {}
    for row in read_json(ROOT / "assets/resources/Opening/title_script.json")["textRows"]:
        line = "".join(" " if g["space"] else glyphs[g["code"]] for g in row["glyphs"])
        pages.setdefault(row["page"], []).append(line)
    for lines in pages.values():
        yield "\n".join(lines)


def corpus():
    found = {}
    for path in sorted((ROOT / "assets").rglob("*.json")):
        if path != TABLE:
            for text in walk(read_json(path)):
                found.setdefault(text, path)
    for path in sorted((ROOT / "game").rglob("*")):
        if path.suffix in {".gd", ".tscn"}:
            for text in literals(path):
                found.setdefault(text, path)
    for text in opening_pages():
        found.setdefault(text, Path("title_script.json"))
    return {text: path for text, path in found.items() if HAN.search(text)}


def dictionary_phrases():
    """从已安装的 opencc 取出 s2tw 分词用的词组。"""
    package = Path(opencc.__file__).parent / "clib"
    tool = next((package / "bin").glob("opencc_dict*"))
    phrases = set()
    with tempfile.TemporaryDirectory() as folder:
        for name in ("STPhrases", "STPhrases_GeneratedFromRegionalPhrases"):
            output = Path(folder) / f"{name}.txt"
            subprocess.run([tool, "-i", package / f"share/opencc/{name}.ocd2", "-o", output,
                            "-f", "ocd2", "-t", "text"], check=True, capture_output=True)
            for line in output.read_text(encoding="utf-8").splitlines():
                phrases.add(line.split("\t")[0])
    phrases.discard("")
    return phrases


def convert(text, phrases, characters, longest):
    body = BREAK.sub("", text)
    result = []
    i = 0
    while i < len(body):
        for size in range(min(longest, len(body) - i), 1, -1):
            hit = phrases.get(body[i:i + size])
            if hit is not None:
                result.append(hit)
                i += size
                break
        else:
            result.append(characters.get(body[i], body[i]))
            i += 1
    flat = "".join(result)
    output, start, removed = [], 0, 0
    for gap in BREAK.finditer(text):
        end = gap.start() - removed
        output += flat[start:end], gap[0]
        start = end
        removed += len(gap[0])
    return "".join(output) + flat[start:]


def build():
    texts = corpus()
    s2tw = opencc.OpenCC("s2tw")
    known = dictionary_phrases()
    longest = max(map(len, known))
    used = set()
    for text in texts:
        body = BREAK.sub("", text)
        for i in range(len(body)):
            for size in range(2, min(longest, len(body) - i) + 1):
                if body[i:i + size] in known:
                    used.add(body[i:i + size])
    phrases = {p: s2tw.convert(p) for p in sorted(used)}
    characters = {c: s2tw.convert(c) for c in sorted(set("".join(texts))) if s2tw.convert(c) != c}
    # 第二把尺：同一段文字交给 OpenCC，结果必须一致。
    for text in texts:
        ours = BREAK.sub("", convert(text, phrases, characters, longest))
        theirs = s2tw.convert(BREAK.sub("", text))
        if ours != theirs:
            sys.exit(f"与 OpenCC 不同：{text!r}\n  {ours!r}\n  {theirs!r}")
    overrides = read_json(OVERRIDES)
    manual = overrides["phrases"]
    phrases.update(manual)
    phrases.update(overrides["composed"])
    for source, target in [*phrases.items(), *characters.items()]:
        if len(source) != len(target):
            sys.exit(f"长度改变：{source} -> {target}")
    longest = max(map(len, phrases))
    cases = {text: convert(text, phrases, characters, longest) for text in [*texts, *overrides["composed"]]}
    flat = [(BREAK.sub("", a), BREAK.sub("", b)) for a, b in cases.items()]
    for source, target in manual.items():
        places = [b[m.start():m.end()] for a, b in flat for m in re.finditer(re.escape(source), a)]
        if not places:
            sys.exit(f"覆写表里的「{source}」已经不在项目里")
        if target not in places:  # 前面的字先被别的词组用掉，要改写更长的词
            sys.exit(f"覆写没有生效：{source} -> {target}，实际是 {sorted(set(places))}")
    return texts, phrases, characters, cases


def dump(value):
    return json.dumps(value, ensure_ascii=False, indent=1) + "\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--list", action="store_true")
    options = parser.parse_args()
    texts, phrases, characters, cases = build()
    if options.list:
        for text, path in texts.items():
            if len(text) <= 12 and cases[text] != text:
                print(f"{text}\t{cases[text]}\t{path.name}")
        return
    outputs = {
        TABLE: dump({"source": f"OpenCC {version('opencc')} s2tw + tools/zh_hant/overrides.json",
                     "phrases": phrases, "characters": characters}),
        CASES: dump(cases),
    }
    print(f"{len(texts)} 条字符串，{len(phrases)} 个词组，{len(characters)} 个单字，"
          f"{sum(a != b for a, b in cases.items())} 条会改变")
    stale = [path for path, text in outputs.items()
             if not path.exists() or path.read_text(encoding="utf-8") != text]
    if options.check:
        for path in stale:
            print("已过期：", path.relative_to(ROOT))
        sys.exit(1 if stale else 0)
    for path in stale:
        path.write_text(outputs[path], encoding="utf-8", newline="\n")
        print("已更新：", path.relative_to(ROOT), path.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
