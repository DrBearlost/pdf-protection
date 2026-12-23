#!/usr/bin/env python3
"""Unit tests for pdfcloak's ToUnicode CMap parsing / permutation."""
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "scripts"))
import pdfcloak as pc  # noqa: E402

cmap = b"""/CIDInit /ProcSet findresource begin
12 dict begin
begincmap
/CIDSystemInfo <</Registry (Adobe) /Ordering (UCS) /Supplement 0>> def
/CMapName /Test def
/CMapType 2 def
2 begincodespacerange
<0000> <FFFF>
<000000> <FFFFFF>
endcodespacerange
2 beginbfrange
<0001> <0003> <0041>
<0004> <0005> [<0061> <0062>]
endbfrange
2 beginbfchar
<0010> <00660069>
<0011> <4E2D6587>
endbfchar
endcmap
end end
"""
cs, pairs = pc.parse_tounicode(cmap)
d = dict(pairs)
assert d[b"0001"] == b"0041" and d[b"0003"] == b"0043", d
assert d[b"0004"] == b"0061" and d[b"0005"] == b"0062", d
assert d[b"0010"] == b"00660069", d
assert d[b"0011"] == b"4E2D6587", d
assert len(pairs) == 7, len(pairs)

new = pc.permute_pairs(pairs, random.Random(42))
assert len(new) == len(pairs)
assert all(a[0] == b[0] for a, b in zip(pairs, new))
assert sorted(v for _, v in new) == sorted(v for _, v in pairs)
fixed = sum(1 for a, b in zip(pairs, new) if a[1] == b[1])
assert fixed <= 1, fixed

out = pc.build_cmap(cs, new)
assert b"beginbfchar" in out and b"endcmap" in out
_, pairs2 = pc.parse_tounicode(out)
assert sorted(v for _, v in pairs2) == sorted(v for _, v in pairs)
print("CMap unit tests PASSED: pairs=%d fixed_points=%d roundtrip=%d" % (len(pairs), fixed, len(pairs2)))

g = pc._gibberish("Annual Report 2026 年度报告", random.Random(1))
assert len(g) == len("Annual Report 2026 年度报告") and g != "Annual Report 2026 年度报告"
print("gibberish layer PASSED:", repr(g))
