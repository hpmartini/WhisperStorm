#!/usr/bin/env python3
"""Scores dictation-bench output: word error rate and words lost at the start and end, per mode.

usage: score.py <corpus dir> <results.tsv> [--detail]
A word counts as lost at the start (end) when the alignment against the reference deletes it before any other
reference word was recognised (after the last one) — a missing word, not a misheard one. Case and punctuation are
ignored; a hyphen splits words. An empty result loses every word.
"""
import re
import sys
import unicodedata
from collections import defaultdict
from pathlib import Path


def words(text):
    text = unicodedata.normalize("NFC", text).lower().replace("-", " ")
    return re.sub(r"[^\w]+", " ", text).split()


def align(ref, hyp):
    """Levenshtein alignment; returns (edits, ops) with ops in order: 'ok', 'sub', 'del', 'ins'."""
    n, m = len(ref), len(hyp)
    d = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1):
        d[i][0] = i
    for j in range(m + 1):
        d[0][j] = j
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (ref[i - 1] != hyp[j - 1]))
    ops, i, j = [], n, m
    while i or j:
        if i and j and d[i][j] == d[i - 1][j - 1] + (ref[i - 1] != hyp[j - 1]):
            ops.append("ok" if ref[i - 1] == hyp[j - 1] else "sub"); i -= 1; j -= 1
        elif i and d[i][j] == d[i - 1][j] + 1:
            ops.append("del"); i -= 1
        else:
            ops.append("ins"); j -= 1
    return d[n][m], ops[::-1]


def edge_loss(ops):
    """Reference words deleted before the first / after the last recognised (matched or misheard) word."""
    ref_ops = [op for op in ops if op != "ins"]
    lead = next((i for i, op in enumerate(ref_ops) if op != "del"), len(ref_ops))
    if lead == len(ref_ops):
        return lead, 0
    trail = next(i for i, op in enumerate(reversed(ref_ops)) if op != "del")
    return lead, trail


def main():
    corpus, results = Path(sys.argv[1]), Path(sys.argv[2])
    detail = "--detail" in sys.argv
    refs = {p.stem: (p.read_text().split("\t", 1) + [""])[1].strip() for p in corpus.glob("*.txt")}
    totals = defaultdict(lambda: {"err": 0, "ref": 0, "lost": 0, "lossy": [], "n": 0})
    for line in results.read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        rid, mode, _seconds, hyp = (line.split("\t") + [""])[:4]
        ref = words(refs[rid])
        err, ops = align(ref, words(hyp))
        lead, trail = edge_loss(ops)
        t = totals[mode]
        t["err"] += err; t["ref"] += len(ref); t["n"] += 1
        if lead or trail:
            t["lost"] += lead + trail
            t["lossy"].append(f"{rid}(-{lead}/-{trail})")
        if detail:
            print(f"{rid} {mode:9} wer {err}/{len(ref)} start-{lead} end-{trail} | {hyp}")
    print(f"| mode | dictations | WER | words lost at start/end | dictations losing words at start/end |")
    print(f"| --- | --- | --- | --- | --- |")
    for mode, t in totals.items():
        wer = 100 * t["err"] / max(t["ref"], 1)
        print(f"| {mode} | {t['n']} | {t['err']}/{t['ref']} = {wer:.1f} % | {t['lost']} | "
              f"{len(t['lossy'])}: {' '.join(t['lossy']) or '-'} |")


if __name__ == "__main__":
    main()
