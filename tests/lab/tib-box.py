#!/usr/bin/env python3
"""Lab test for the shared turn-in box (MpProgress.gml, p_tibd). Needs a running lab with the quest at the box stage.
Usage: MISTRIA_LAB=<lab> tib-box.py <quest> sim <itemA> <nA> <itemB> <nB> | solo <a|b> <item> <n> | show
sim: a and b put at the same moment; passes when both boxes are equal after settling, equal to box before plus what moved, and
each bag lost exactly what it moved. The helper tools/mmapi.py does the calls."""
import json, os, re, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
MMAPI = os.path.join(HERE, "..", "..", "tools", "mmapi.py")


def call(inst, fn, *args):
    out = subprocess.run([sys.executable, "-I", MMAPI, inst, fn, *map(str, args)], capture_output=True, text=True, timeout=30).stdout
    d = json.loads(out)
    if d.get("error"):
        raise RuntimeError(str(d["error"])[:200])
    return d.get("result")


def box(inst, q):
    r = call(inst, "mp_lab_box", q, "", 0)
    if not isinstance(r, list):
        raise RuntimeError("box %s: %s" % (inst, r))
    out = {}
    for e in r:
        k, n = re.match(r"(.+)x(\d+)$", e).groups()
        out[k] = out.get(k, 0) + int(n)
    return out


def bag(inst, item):
    return call(inst, "mp_lab_count", item)


def settle(q, tries=40):
    """Wait until both boxes are equal and unchanged for 3 s; return the box (or both when they never agree)."""
    last, since = None, 0
    for _ in range(tries):
        a, b = box("a", q), box("b", q)
        if a == b and a == last:
            since += 1
            if since >= 3:
                return a, b
        else:
            since = 0
        last = a if a == b else None
        time.sleep(1)
    return box("a", q), box("b", q)


def delta_add(base, item, n):
    d = dict(base)
    d[item] = d.get(item, 0) + n
    if d[item] == 0:
        del d[item]
    return d


def sim(q, ia, na, ib, nb):
    items = {ia, ib}
    before = box("a", q)
    bagb = {(i, it): bag(i, it) for i in "ab" for it in items}
    res = {}
    ta = threading.Thread(target=lambda: res.__setitem__("a", call("a", "mp_lab_box_put", q, ia, na)))
    tb = threading.Thread(target=lambda: res.__setitem__("b", call("b", "mp_lab_box_put", q, ib, nb)))
    ta.start(); tb.start(); ta.join(); tb.join()
    ma, mb = res["a"]["moved"], res["b"]["moved"]
    want = delta_add(delta_add(before, ia, ma), ib, mb)
    a, b = settle(q)
    ok = a == b == want
    bagok = True
    for i, it, m in (("a", ia, ma), ("b", ib, mb)):
        exp = bagb[(i, it)] - m
        got = bag(i, it)
        bagok = bagok and got == exp
    print(json.dumps({"put": {"a": [ia, ma], "b": [ib, mb]}, "before": before, "want": want, "box_a": a, "box_b": b, "box_ok": ok, "bag_ok": bagok}))
    return ok and bagok


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    q, cmd = sys.argv[1], sys.argv[2]
    if cmd == "sim":
        sys.exit(0 if sim(q, sys.argv[3], int(sys.argv[4]), sys.argv[5], int(sys.argv[6])) else 1)
    if cmd == "solo":
        inst, item, n = sys.argv[3], sys.argv[4], int(sys.argv[5])
        before = box("a", q)
        r = call(inst, "mp_lab_box_put", q, item, n)
        want = delta_add(before, item, r["moved"])
        a, b = settle(q)
        print(json.dumps({"moved": r["moved"], "want": want, "box_a": a, "box_b": b, "ok": a == b == want}))
        sys.exit(0 if a == b == want else 1)
    print(json.dumps({"a": box("a", q), "b": box("b", q)}))


if __name__ == "__main__":
    main()
