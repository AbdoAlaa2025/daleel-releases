#!/usr/bin/env python3
"""فحص الفراغ من الصورة نفسها — لكل شاشة، حتى اللي مالهاش شريط تنقل.

فحص شريط التنقل بيقيس المسافة بين آخر عنصر والشريط، وبيتخطى (SKIP) أي شاشة
مالهاش شريط — يعني ٨ شاشات من ١٤ كانت بره أي قياس. الفحص ده بيقيس الحاجة اللي
المستخدم بيشوفها في الصورة:

  • فراغ فوق المحتوى (leading): المحتوى بيبدأ متأخر = بلوك عايم في نص صفحة.
  • فراغ جوه المحتوى (hole): فجوة بين عنصرين = الشاشة مقطوعة.
  • فراغ تحت المحتوى (trailing): مساحة القايمة اللي هتتملى — مسموح، بيتطبع للمعلومة.

الفشل: leading > ٢٠٪ أو hole > ٢٥٪ من ارتفاع المحتوى المقيس.
"""
import sys
from PIL import Image

LEADING_MAX = 0.20
HOLE_MAX = 0.25
TOP_CHROME = 0.04      # شريط الحالة
BOTTOM_CHROME = 0.10   # شريط التنقل (لو موجود) — بيتشال من القياس
ROW_MIN = 0.005        # نسبة بكسلات مختلفة عن الخلفية تعتبر «صف فيه محتوى»
BG_TOLERANCE = 18


def rows_with_content(path):
    im = Image.open(path).convert("RGB")
    w, h = im.size
    px = im.load()
    # لون الخلفية = أكثر لون متكرر (بخطوة ٤ بكسل للسرعة)
    counts = {}
    for y in range(0, h, 4):
        for x in range(0, w, 4):
            c = px[x, y]
            counts[c] = counts.get(c, 0) + 1
    bg = max(counts, key=counts.get)
    top = int(h * TOP_CHROME)
    bottom = int(h * (1 - BOTTOM_CHROME))
    flags = []
    for y in range(top, bottom):
        diff = 0
        for x in range(0, w, 2):
            c = px[x, y]
            if abs(c[0] - bg[0]) + abs(c[1] - bg[1]) + abs(c[2] - bg[2]) > BG_TOLERANCE:
                diff += 1
        flags.append(diff / (w / 2) > ROW_MIN)
    return flags, top, h


def main():
    path, screen = sys.argv[1], sys.argv[2]
    flags, top, h = rows_with_content(path)
    # خط رفيع (حد كارت، فاصل) مش «محتوى»: بنعتبر البلوك محتوى لو طوله ٤ صفوف
    # على الأقل. من غير الشرط ده، حد شريط التنقل كان بيتحسب آخر عنصر ويصنع فجوة وهمية.
    blocks, cur = [], None
    for i, f in enumerate(flags + [False]):
        if f and cur is None:
            cur = i
        if not f and cur is not None:
            if i - cur >= 4:
                blocks.append((cur, i - 1))
            cur = None
    if not blocks:
        print(f"{screen}\tFAIL\tالصورة مفيهاش محتوى مقروء — الفحص ماحصلش")
        return 1
    first, last = blocks[0][0], blocks[-1][1]
    flags = [any(a <= i <= b for a, b in blocks) for i in range(len(flags))]
    idx = [i for i, f in enumerate(flags) if f]
    if not idx:
        print(f"{screen}\tFAIL\tالصورة مفيهاش محتوى مقروء — الفحص ماحصلش")
        return 1
    first, last = idx[0], idx[-1]
    span = last - first + 1
    # أطول فجوة بين أول وآخر محتوى
    hole, cur = 0, None
    for i in range(first, last + 1):
        if not flags[i] and cur is None:
            cur = i
        if flags[i] and cur is not None:
            hole = max(hole, i - cur)
            cur = None
    leading = first
    trailing = len(flags) - 1 - last
    lead_pct = round(100 * leading / span)
    hole_pct = round(100 * hole / span)
    trail_pct = round(100 * trailing / span)
    bad = []
    if leading > span * LEADING_MAX:
        bad.append(f"المحتوى بيبدأ متأخر ({lead_pct}%)")
    if hole > span * HOLE_MAX:
        bad.append(f"فجوة جوه المحتوى ({hole_pct}%)")
    verdict = "FAIL" if bad else "PASS"
    detail = f"lead={lead_pct}% hole={hole_pct}% trail={trail_pct}% (span={span}px)"
    if bad:
        detail += "\t" + " · ".join(bad)
    print(f"{screen}\t{verdict}\t{detail}")
    return 0 if verdict == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
