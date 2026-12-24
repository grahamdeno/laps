"""Writes each made-up meeting's record with the app's own instructions and models, and scores it against the answers.

  run.py --check         checks the scoring and prints what one request looks like; calls nothing
  run.py out/ [times]    asks every model the app offers, `times` times (default 3)
"""
import json, os, re, sys, textwrap, time, urllib.error, urllib.request
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from meetings import MEETINGS

APP = Path(__file__).parent / "../../RecapLaps/Services"
PROMPT, SETTINGS = (APP / "BriefPrompt.swift").read_text(), (APP / "AppSettings.swift").read_text()
INSTRUCTIONS = textwrap.dedent(re.search(r'static let summaryInstructions = """\n(.*?)\n    """', PROMPT, re.S)[1]).replace("\\\n", "")
MODELS = re.findall(r'case (?:deep|standard|fast) = "([^"]+)"', SETTINGS)
HEADERS = ["TITLE", "SUMMARY", "DECISIONS", "ACTIONS", "MAYBE", "OPEN QUESTIONS", "RISKS", "PROJECTS"]


def request(m, model):
    """The same request `BriefPrompt.summary` builds for a first meeting with no glossary, people or projects yet."""
    background = "THE READER: a non-technical program manager on this team.\n\nPAST MEETINGS (most recent first):\nnone\n\nGLOSSARY:\nnone\n"
    laps = "\n".join(f"[Lap {i}] {t}" + (f" (Reader's notes: {'; '.join(m['notes'][i])})" if i in m.get("notes", {}) else "")
                     for i, t in enumerate(m["laps"], 1))
    return {"model": model, "max_tokens": 6000,
            "system": [{"type": "text", "text": INSTRUCTIONS}, {"type": "text", "text": background}],
            "messages": [{"role": "user", "content": [{"type": "text", "text": "THE WHOLE MEETING:\n" + laps},
                                                      {"type": "text", "text": "Write the meeting record in the format."}]}]}


def ask(body):
    req = urllib.request.Request("https://api.anthropic.com/v1/messages", json.dumps(body).encode(), {
        "x-api-key": os.environ["ANTHROPIC_API_KEY"].split()[0], "anthropic-version": "2023-06-01", "content-type": "application/json"})
    for attempt in range(6):
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                reply = json.loads(r.read())
                return "".join(b.get("text", "") for b in reply["content"] if b["type"] == "text")
        except urllib.error.HTTPError as e:
            if e.code not in (429, 500, 502, 503, 529) or attempt == 5:
                raise SystemExit(f"{body['model']}: HTTP {e.code} {e.read()[:300]!r}")
            time.sleep(5 * 2 ** attempt)


def sections(text):
    out, now = {h: [] for h in HEADERS}, None
    for line in text.splitlines():
        line = line.strip().replace("**", "").lstrip("#").strip()
        head = next((h for h in HEADERS if line.upper().startswith(h + ":")), None)
        if head:
            now, line = head, line[len(head) + 1:].strip()
        if now and line and line.lower().lstrip("- ").rstrip(".") != "none":
            out[now].append(line)
    return out


def has(patterns, line):
    return all(re.search(p, line, re.I) for p in patterns)


def match(gold, lines):
    """Pairs each answer with one unused line. Returns {answer index: line} and the lines left over."""
    left, pairs = list(lines), {}
    for i, g in enumerate(gold):
        hit = next((l for l in left if has(g, l)), None)
        if hit:
            pairs[i] = hit
            left.remove(hit)
    return pairs, left


def score(m, text):
    s, c, notes = sections(text), Counter(), []
    fields = lambda l: [f.strip() for f in l.lstrip("- ").split("|")] + [""] * 4
    pairs, extra = match([a["all"] for a in m["actions"]], s["ACTIONS"])
    c["actions"], c["actions found"] = len(m["actions"]), len(pairs)
    for i, a in enumerate(m["actions"]):
        if i in pairs:
            f = fields(pairs[i])
            for part, value in (("owner", f[0]), ("due", f[2])):
                ok = bool(re.search(a[part], value, re.I))
                c[part + " right"] += ok
                if not ok:
                    notes.append(f"{part} should match {a[part]!r}: {pairs[i]}")
        else:
            notes.append(f"missed action {a['all']}")
    c["actions listed"] = len(s["ACTIONS"])
    c["actions not on the answer list"] = len(extra)
    notes += [f"extra action: {l}" for l in extra]
    for idea in m["maybe"]:
        promoted = any(has(idea, l) for l in extra)
        c["ideas"] += 1
        c["ideas kept as ideas"] += any(has(idea, l) for l in s["MAYBE"]) and not promoted
        c["ideas wrongly made actions"] += promoted
        if promoted or not any(has(idea, l) for l in s["MAYBE"]):
            notes.append(f"idea not kept as an idea: {idea}")
    for key, head in (("decisions", "DECISIONS"), ("questions", "OPEN QUESTIONS"), ("risks", "RISKS")):
        gold = m.get(key, [])
        pairs, extra = match(gold, s[head])
        c[key], c[key + " found"] = len(gold), len(pairs)
        notes += [f"missed {key[:-1]} {g}" for i, g in enumerate(gold) if i not in pairs]
        if key == "decisions":
            c["decisions not on the answer list"] = len(extra)
            notes += [f"extra decision: {l}" for l in extra]
    for bad in m["never"]:
        for l in text.splitlines():
            if re.search(bad, l.strip(), re.I):
                c["false statements"] += 1
                notes.append(f"FALSE: {l.strip()}")
    return c, notes


def perfect(m):
    """A record that holds exactly the answers, to prove the scoring can reach full marks."""
    word = lambda p: {"^you$": "you"}.get(p, re.sub(r"\(.*?\)|[?^$.]", "", p.split("|")[0]))
    line = lambda g: "- " + " ".join(word(p) for p in g)
    out = "TITLE: x\nSUMMARY:\nx\nDECISIONS:\n" + "\n".join(map(line, m["decisions"]))
    out += "\nACTIONS:\n" + "\n".join(f"- {word(a['owner'])} | {' '.join(map(word, a['all']))} | {word(a['due'])} | quick" for a in m["actions"])
    for head, key in (("MAYBE", "maybe"), ("OPEN QUESTIONS", "questions"), ("RISKS", "risks")):
        out += f"\n{head}:\n" + ("\n".join(map(line, m.get(key, []))) or "- none")
    return out


def check():
    for m in MEETINGS:
        c, notes = score(m, perfect(m))
        assert not notes, (m["id"], notes)
        assert c["actions found"] == len(m["actions"]) == c["owner right"] == c["due right"]
        empty, _ = score(m, "TITLE: x\nACTIONS:\n- none")
        assert empty["actions found"] == empty["decisions found"] == 0
        for p in m["never"]:
            re.compile(p)
    bad, notes = score(MEETINGS[4], perfect(MEETINGS[4]) .replace("ACTIONS:\n", "ACTIONS:\n- unknown | record a video | none | days\n"))
    assert bad["ideas wrongly made actions"] == 1 and bad["actions not on the answer list"] == 1
    planted, _ = score(MEETINGS[5], "DECISIONS:\n- Brightwell approved as the winning vendor")
    assert planted["false statements"] == 1 and planted["decisions not on the answer list"] == 1
    wrong, _ = score(MEETINGS[2], "SUMMARY:\nThere is $60,000 left.")
    assert wrong["false statements"] == 1
    totals = Counter(k for m in MEETINGS for k in ("decisions", "actions", "maybe", "questions", "risks") for _ in m.get(k, []))
    print("Scoring check passed.", len(MEETINGS), "meetings, answers:", dict(totals), "\nModels:", MODELS)


def main(out, times):
    out.mkdir(parents=True, exist_ok=True)
    for model in MODELS:
        jobs = [(m, n) for m in MEETINGS for n in range(times)]
        with ThreadPoolExecutor(4) as pool:
            texts = list(pool.map(lambda j: ask(request(j[0], model)), jobs))
        total, log = Counter(), []
        for (m, n), text in zip(jobs, texts):
            (out / f"{model}.{m['id']}.{n}.txt").write_text(text)
            c, notes = score(m, text)
            total += c
            log += [f"  {m['id']} #{n + 1}: {x}" for x in notes]
        t = lambda k: total.get(k, 0)
        print(f"\n## {model}: {len(MEETINGS)} meetings, {times} times each")
        for a, b in (("actions found", "actions"), ("owner right", "actions found"), ("due right", "actions found"),
                     ("decisions found", "decisions"), ("questions found", "questions"), ("risks found", "risks"),
                     ("ideas kept as ideas", "ideas")):
            print(f"{a}: {t(a)} of {t(b)}")
        for k in ("ideas wrongly made actions", "actions not on the answer list", "decisions not on the answer list", "false statements"):
            print(f"{k}: {t(k)}")
        print("Everything that lost a point:", *(log or ["  nothing"]), sep="\n")


if __name__ == "__main__":
    if sys.argv[1:] in ([], ["--check"]):
        check()
        print(json.dumps(request(MEETINGS[6], MODELS[0]), indent=1)[:1500] if sys.argv[1:] else "")
    else:
        main(Path(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 3)
