#!/usr/bin/env python3
"""Differential cases for native/net/json.c: Python's json module is the reference, narrowed to what the C checker promises
(plan section 3): strict UTF-8, root is an object, depth <= 64, no NaN/Infinity, no lone surrogates. Writes json_diff.txt next to
this file as "<1|0> <hex>" lines; tests/test_json.c reads it. Deterministic (fixed seed). Run: python3 -I json_diff.py"""
import json
import os
import random
import sys

sys.set_int_max_str_digits(0)
MAX_DEPTH = 64


def _no_constant(name):
    raise ValueError(name)


def depth(v):
    # iterative: the cases nest deeper than Python's own recursion would like
    best, stack = 0, [(v, 1)]
    while stack:
        x, d = stack.pop()
        if isinstance(x, (dict, list)):
            best = max(best, d)
            stack.extend((c, d + 1) for c in (x.values() if isinstance(x, dict) else x))
            if isinstance(x, dict):
                stack.extend((k, d + 1) for k in x)
        elif isinstance(x, str):
            x.encode("utf-8")  # raises on a lone surrogate
    return best


def verdict(raw):
    try:
        text = raw.decode("utf-8")
        if text.startswith("﻿"):
            return 0
        value = json.loads(text, parse_constant=_no_constant)
        return 1 if isinstance(value, dict) and depth(value) <= MAX_DEPTH else 0
    except (ValueError, UnicodeError, RecursionError):
        return 0


SEEDS = [
    b'{}', b'{"a":1}', b'{"player_id":"p1","x":12,"t":-1.5e3,"ok":true,"no":false,"n":null}',
    b'{"players":[{"player_id":"j","t":1},{"player_id":"h","ev":[[1,2],[3,{"k":"v"}]]}]}',
    b'{"s":"\\u00e9\\ud83d\\ude00\\n\\t\\"\\\\\\/\\b\\f\\r","r":"\xc3\xa9\xe2\x82\xac\xf0\x9f\x98\x80"}',
    b'{"n":[0,-0,1.0,1e5,1E+5,1e-5,-12.5e-3,123456789012345678901234567890]}',
    b' \t\r\n{ "a" : [ ] , "b" : { } } \n',
]
HAND = [
    b'', b' ', b'[]', b'1', b'"x"', b'null', b'{', b'}', b'{"a"}', b'{"a":}', b'{"a":1,}', b'{,}', b'{"a":1 "b":2}', b'{"a":[1,]}',
    b'{"a":[,1]}', b'{"a":01}', b'{"a":-}', b'{"a":1.}', b'{"a":.5}', b'{"a":1e}', b'{"a":1e+}', b'{"a":+1}', b'{"a":NaN}',
    b'{"a":Infinity}', b'{"a":-Infinity}', b'{"a":tru}', b'{"a":nul}', b'{"a":"\x01"}', b'{"a":"\x7f"}', b'{"a":"\\x"}',
    b'{"a":"\\u12"}', b'{"a":"\\u12g4"}', b'{"a":"\\ud800"}', b'{"a":"\\udc00"}', b'{"a":"\\ud800\\u0041"}',
    b'{"a":"\\ud83d\\ude00"}', b'{"\\ud800":1}', b'{"a":"\xc0\xaf"}', b'{"a":"\xed\xa0\x80"}', b'{"a":"\xf4\x90\x80\x80"}',
    b'{"a":"\xf0\x8f\xbf\xbf"}', b'{"a":"\xe0\x9f\xbf"}', b'{"a":"\xc3"}', b'{"a":"\x80"}', b'{"a":"\xff"}', b'\xef\xbb\xbf{}',
    b'{}{}', b'{} x', b'{"a":1}/**/', b'{"a":1}\x00', b'{"a":"unterminated}', b'{"a":[[[[]]]]}', b'{"a":{"b":{"c":{}}}}',
    b'{"a":"\x00"}', b'{"a":"\\u0000"}', b'{\x0b"a":1}', b'{\x0c"a":1}', b'{"a":1,"a":2}', b'{"a":true,"b":false,"c":null}',
    b'{"a":-0.0e-0}', b'{"a":1E400}', b'{"a":-1e-400}', b'{"a" :1}', b"{'a':1}", b'{"a":"\\/"}', b'{a:1}',
]


def nested(levels):
    # the root object plus levels - 1 arrays: depth == levels
    return b'{"a":' + b'[' * (levels - 1) + b']' * (levels - 1) + b'}'


def nested_obj(levels):
    return b'{"a":' + b'{"x":' * (levels - 2) + b'{}' + b'}' * (levels - 2) + b'}'


def mutate(rnd, data):
    b = bytearray(data)
    for _ in range(rnd.randint(1, 3)):
        op = rnd.randrange(4)
        pos = rnd.randrange(len(b) + 1)
        if op == 0 and b:
            del b[min(pos, len(b) - 1)]
        elif op == 1:
            b.insert(pos, rnd.choice(b'{}[]",:\\-+.eE0123456789 tfnu\x00\x1f\x7f\x80\xc3\xed\xf0\xff'))
        elif op == 2 and b:
            b[min(pos, len(b) - 1)] = rnd.randrange(256)
        else:
            src = rnd.choice(SEEDS)
            i = rnd.randrange(len(src))
            b[pos:pos] = src[i:i + rnd.randint(1, 8)]
    return bytes(b)


def main():
    rnd = random.Random(20261206)
    cases = list(SEEDS) + HAND
    cases += [nested(d) for d in (63, 64, 65, 100)] + [nested_obj(d) for d in (63, 64, 65)]
    cases += [b'{"a":' + b'[' * 64 + b']' * 63 + b'}']  # unbalanced at depth 65
    for _ in range(6000):
        cases.append(mutate(rnd, rnd.choice(SEEDS)))
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "json_diff.txt")
    with open(out, "w", encoding="ascii") as f:
        for c in cases:
            f.write(f"{verdict(c)} {c.hex() or '-'}\n")
    print(f"wrote {len(cases)} cases, {sum(verdict(c) for c in cases)} valid, to {out}")


if __name__ == "__main__":
    main()
