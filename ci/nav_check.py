#!/usr/bin/env python3
"""فحص: آخر عنصر في الشاشة لازم يبان كامل فوق شريط التنقل السفلي."""
import io, re, sys

NAV_LABELS = {"اليوم", "المساعد", "مكتبتي", "أنا"}
MIN_GAP_PX = 20

def nodes(xml):
    out = []
    for m in re.finditer(r'<node\b[^>]*>', xml):
        tag = m.group(0)
        t = re.search(r'text="([^"]*)"', tag)
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
        if not b:
            continue
        out.append((t.group(1) if t else "", int(b.group(1)), int(b.group(2)), int(b.group(3)), int(b.group(4))))
    return out

def main():
    path, screen = sys.argv[1], sys.argv[2]
    xml = io.open(path, encoding="utf-8", errors="ignore").read()
    ns = nodes(xml)
    if not ns:
        print(f"{screen}\tFAIL\tالـdump فاضي — مفيش عناصر، يعني الفحص ماحصلش")
        return 1
    labels = [n for n in ns if n[0].strip() in NAV_LABELS]
    if not labels:
        print(f"{screen}\tSKIP\tمفيش شريط تنقل")
        return 0
    # شريط التنقل هو الصف اللي في الآخر تحت. قبل كده كنا بناخد أول صف بيلاقيه،
    # وفي شاشات «مكتبتي» و«المساعد» عنوان الشاشة نفسه بنفس كلمة زر التنقل،
    # فالفحص كان بيحسب عنوان الشاشة على إنه الشريط ويرجع FAIL كدب على شاشتين سليمتين.
    nav_top = max(n[2] for n in labels) - 45
    content = [n for n in ns if n[0].strip() and n[0].strip() not in NAV_LABELS and n[4] <= nav_top + 5]
    if not content:
        print(f"{screen}\tFAIL\tفيه شريط تنقل بس مفيش محتوى مقروء فوقه — الفحص ماحصلش")
        return 1
    last = max(content, key=lambda n: n[4])
    gap = nav_top - last[4]
    ok = gap >= MIN_GAP_PX
    print(f"{screen}\t{'PASS' if ok else 'FAIL'}\tgap={gap}px\tآخر عنصر: {last[0][:40]}")
    return 0 if ok else 1

if __name__ == "__main__":
    sys.exit(main())
