#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""يمشي شاشات مِصراف واحدة واحدة على المحاكي ويصوّر كل شاشة على حدة.

لكل بلاطة في الشبكة: يدوّر عليها بالنص في شجرة uiautomator، يدوس على نصها،
يستنى العنوان المتوقّع يظهر، يصوّر، يرجع. المخرجات:
  shots/NN.png        لقطة كل شاشة
  shots/summary.json  اسم البلاطة + العنوان اللي ظهر + متوسط إضاءة اللقطة
"""
import json
import os
import re
import subprocess
import sys
import time

PKG = os.environ.get("PKG", "com.aladdinadv.expensemanager")
GROUP = os.environ.get("GROUP", "ci/groups/g1.json")
OUT = os.environ.get("OUT", "shots")
DEV = os.environ.get("DEV", "emulator-5554")
SCREEN_H = int(os.environ.get("SCREEN_H", "1920"))
ADB = ["adb", "-s", DEV]

AR_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")
DIACRITICS = re.compile(r"[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u0640]")
NODE_RE = re.compile(r"<node\b[^>]*>")
ATTR_RE = re.compile(r'([\w-]+)="([^"]*)"')
BOUNDS_RE = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")


def log(*a):
    print(*a, flush=True)


def run(args, timeout=240, text=True):
    p = subprocess.run(ADB + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    return p.stdout.decode("utf-8", "ignore") if text else p.stdout


def shell(cmd, timeout=240):
    return run(["shell", cmd], timeout)


def norm(s):
    s = (s or "").translate(AR_DIGITS)
    s = DIACRITICS.sub("", s)
    s = s.replace("أ", "ا").replace("إ", "ا").replace("آ", "ا")
    s = s.replace("ى", "ي").replace("ة", "ه")
    s = re.sub(r"\s+", " ", s).strip()
    return s


def dump_xml():
    shell("uiautomator dump /sdcard/u.xml")
    x = run(["exec-out", "cat", "/sdcard/u.xml"])
    if "<hierarchy" not in x:
        shell("uiautomator dump --compressed /sdcard/u.xml")
        x = run(["exec-out", "cat", "/sdcard/u.xml"])
    return x


def parse(xml):
    out = []
    for m in NODE_RE.finditer(xml):
        a = dict(ATTR_RE.findall(m.group(0)))
        b = BOUNDS_RE.search(a.get("bounds", ""))
        if not b:
            continue
        a["b"] = tuple(int(v) for v in b.groups())
        out.append(a)
    return out


def nodes():
    return parse(dump_xml())


def texts_of(ns):
    t = []
    for n in ns:
        v = (n.get("text") or "").strip()
        if v:
            t.append(v)
    return t


def tap_node(n):
    x1, y1, x2, y2 = n["b"]
    cx, cy = (x1 + x2) // 2, (y1 + y2) // 2
    shell("input tap %d %d" % (cx, cy))
    return cx, cy


def find(ns, want):
    """أول عنصر نصّه/وصفه يطابق المطلوب: بالظبط، بعدين بداية، بعدين احتواء فريد."""
    w = norm(want)
    if not w:
        return None
    tiers = {0: [], 1: [], 2: []}
    for n in ns:
        for attr in ("text", "content-desc"):
            v = (n.get(attr) or "").strip()
            if not v:
                continue
            nv = norm(v)
            if nv == w:
                tiers[0].append(n)
                break
            # بس لو نص العنصر بيبدأ بالمطلوب. الاتجاه العكسي كان بيخلي تاب
            # «العمليات» في الشريط تحت يطابق بلاطة «العمليات المتكررة».
            if nv.startswith(w):
                tiers[1].append(n)
                break
            if w in nv:
                tiers[2].append(n)
                break
    for k in (0, 1):
        cand = tiers[k]
        if not cand:
            continue
        cand.sort(key=lambda n: n["b"][1])
        return cand[0]
    return None  # مش هدوس على مطابقة جزئية: «بحث» مش «بحث بالصوت»


def settle(max_s=12):
    prev = None
    for _ in range(max_s):
        x = dump_xml()
        if prev is not None and x == prev:
            return parse(x)
        prev = x
        time.sleep(1.2)
    return parse(prev or "")


def title_ok(ns, want):
    """العنوان بيتقرا من الشريط العلوي بس (أول ٤٢٠ بكسل) وبالمطابقة مش بالاحتواء."""
    if not want:
        return False
    w = norm(want)
    for n in ns:
        t = (n.get("text") or "").strip()
        if not t or n["b"][1] >= 420:
            continue
        nt = norm(t)
        if nt == "رجوع":
            continue
        if nt == w or nt.startswith(w):
            return True
    return False


def on_subscreen(ns):
    """هل إحنا جوه شاشة (فيها زرار رجوع فوق) مش على الشبكة؟"""
    for n in ns:
        if (n.get("text") or "").strip() == "رجوع" and n["b"][1] < 420:
            return True
    return False


def ensure_grid():
    """يرجّعنا لشبكة «المزيد» بشكل حتمي: رجوع من أي شاشة، وبعدها دوس على تاب «المزيد» اللي تحت."""
    for _ in range(4):
        ns = nodes()
        if not on_subscreen(ns):
            break
        shell("input keyevent 4")
        time.sleep(1.5)
    ns = nodes()
    cands = [n for n in ns if norm(n.get("text") or "") == norm("المزيد")]
    if cands:
        cands.sort(key=lambda n: n["b"][1])
        tap_node(cands[-1])  # الأوطى = شريط التنقل تحت
        time.sleep(2.5)
    return not on_subscreen(nodes())


def swipe_up():
    shell("input swipe 540 1500 540 700 220")


def swipe_down():
    shell("input swipe 540 700 540 1500 220")


def scroll_top():
    for _ in range(14):
        swipe_down()
    time.sleep(1)


def shot(path):
    data = run(["exec-out", "screencap", "-p"], text=False)
    if not data or data[:8] != b"\x89PNG\r\n\x1a\n":
        shell("screencap -p /sdcard/s.png")
        data = run(["exec-out", "cat", "/sdcard/s.png"], text=False)
    with open(path, "wb") as f:
        f.write(data)
    return len(data)


def lum(path):
    try:
        from PIL import Image
        im = Image.open(path).convert("RGB").resize((108, 192))
        px = list(im.getdata())
        n = len(px)
        mean = sum((r * 299 + g * 587 + b * 114) // 1000 for r, g, b in px) / n
        bright = sum(1 for r, g, b in px if (r * 299 + g * 587 + b * 114) // 1000 > 200) / n
        return round(mean, 1), round(bright * 100, 1)
    except Exception as e:  # noqa
        return None, None


def main():
    with open(GROUP, encoding="utf-8") as f:
        group = json.load(f)
    screens = group["screens"]
    os.makedirs(OUT, exist_ok=True)

    for _ in range(60):
        if "device" in run(["get-state"]):
            break
        time.sleep(2)

    shell("wm size 1080x1920")
    shell("wm density 420")
    shell("settings put system accelerometer_rotation 0")
    shell("settings put system user_rotation 0")
    shell("settings put global window_animation_scale 0")
    shell("settings put global transition_animation_scale 0")
    shell("settings put global animator_duration_scale 0")
    log("night before:", shell("cmd uimode night").strip())
    shell("cmd uimode night yes")
    time.sleep(2)
    log("night after:", shell("cmd uimode night").strip())

    shell("pm grant %s android.permission.POST_NOTIFICATIONS" % PKG)
    shell("am force-stop %s" % PKG)
    time.sleep(1)
    shell("am start -W -n %s/.MainActivity" % PKG)
    time.sleep(6)
    ns = settle(10)
    log("launch texts:", " | ".join(texts_of(ns)[:8]))
    shot(os.path.join(OUT, "00-home.png"))

    # شبكة «المزيد»
    tab = find(ns, "المزيد")
    if tab is None:
        log("NO MORE TAB — stopping")
        return 2
    log("tap المزيد", tap_node(tab))
    time.sleep(3)
    ns = settle(8)
    log("grid texts:", " | ".join(texts_of(ns)[:10]))
    shot(os.path.join(OUT, "01-grid-top.png"))

    summary = []
    for i, s in enumerate(screens, 1):
        tile, want_title = s["tile"], s.get("title", "")
        rec = {"n": i, "tile": tile, "expected_title": want_title}
        found = None
        opened = False
        for attempt in range(3):
            if attempt > 0:
                ensure_grid()
                scroll_top()
            ns = nodes()
            found = find(ns, tile)
            if found is None:
                for _ in range(18):
                    swipe_up()
                    ns = nodes()
                    found = find(ns, tile)
                    if found is not None:
                        break
            if found is not None:
                # البلاطة ممكن تكون جزء منها تحت شريط التنقل، والدوسة على نصّها
                # بتنزل على تاب الشريط بدل البلاطة. فبنزوّمها لفوق الأول.
                for _ in range(4):
                    if found["b"][3] < SCREEN_H - 175:
                        break
                    shell("input swipe 540 1300 540 1000 250")
                    time.sleep(0.5)
                    n2 = find(nodes(), tile)
                    if n2 is None:
                        break
                    found = n2
                tap_node(found)
                opened = True
                break
            log("retry %d: %s مش موجود في الشبكة — رجوع للشبكة وبدأ من فوق" % (attempt + 1, tile))

        if not opened:
            rec.update({"opened": False, "title_ok": False, "top_texts": [], "texts": []})
            summary.append(rec)
            log("MISS", tile)
            continue

        ok, texts, ns = False, [], []
        for attempt in range(3):
            t0 = time.time()
            while time.time() - t0 < 14:
                ns = settle(4)
                texts = texts_of(ns)
                if title_ok(ns, want_title):
                    ok = True
                    break
                if not want_title and len(texts) > 2:
                    ok = True
                    break
                time.sleep(1.5)
            if ok:
                break
            log("title mismatch on %s (attempt %d) — رجوع ومحاولة تانية" % (tile, attempt + 1))
            shell("input keyevent 4")
            time.sleep(1.5)
            scroll_top()
            n2 = None
            for _ in range(18):
                n2 = find(nodes(), tile)
                if n2 is not None:
                    break
                swipe_up()
            if n2 is None:
                break
            tap_node(n2)
        if not texts:
            texts = texts_of(nodes())
        top = [n.get("text") for n in ns if (n.get("text") or "").strip() and n["b"][1] < 420]
        p = os.path.join(OUT, "%02d.png" % i)
        size = shot(p)
        if s.get("scroll"):
            # لقطة تانية بعد سكرول — للشاشات اللي فيها حاجة تحت الطية (زي تقويم الصرف)
            for _ in range(int(s["scroll"])):
                swipe_up()
                time.sleep(0.7)
            time.sleep(1.0)
            p2 = os.path.join(OUT, "%02db.png" % i)
            shot(p2)
            rec["shot2"] = p2
        mean, bright = lum(p)
        rec.update({
            "opened": True,
            "title_ok": ok,
            "top_texts": top[:6],
            "texts": texts[:30],
            "shot": p,
            "bytes": size,
            "mean_lum": mean,
            "bright_pct": bright,
        })
        summary.append(rec)
        log("SHOT %02d %s | ok=%s | title=%s | lum=%s bright=%s%%" % (i, tile, ok, (top[:2] or texts[:2]), mean, bright))

        shell("input keyevent 4")
        time.sleep(1.5)
        # اقفل أي نافذة/شيت فضل مفتوح
        ns = nodes()
        if find(ns, "إغلاق") or find(ns, "تم"):
            shell("input keyevent 4")
            time.sleep(1)

    with open(os.path.join(OUT, "summary.json"), "w", encoding="utf-8") as f:
        json.dump({"group": group.get("name", GROUP), "screens": summary}, f, ensure_ascii=False, indent=1)

    pid = shell("pidof %s" % PKG).strip()
    log("app pid at end:", pid or "DEAD")
    log("== table")
    for r in summary:
        log("%2d | %-28s | open=%s title=%s lum=%s" % (
            r["n"], r["tile"], r.get("opened"), r.get("title_ok"), r.get("mean_lum")))
    bad = [r for r in summary if not r.get("opened")]
    log("opened %d/%d · titles ok %d/%d" % (
        len(summary) - len(bad), len(summary),
        sum(1 for r in summary if r.get("title_ok")), len(summary)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
