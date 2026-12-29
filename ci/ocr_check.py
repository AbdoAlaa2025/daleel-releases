#!/usr/bin/env python3
"""فحص الشاشة من اللقطة نفسها (OCR) + وجود العناصر من الشجرة.

شجرة uiautomator في بعض الشاشات بترجع جزء من المحتوى بس، والصورة هي اللي
المستخدم شايفها. فبنجمع الاتنين:
  • الوجود  → من الشجرة (nav_<screen>.xml) لو موجودة.
  • النص    → من الصورة بالـOCR، بعتبة ٩٠٪.
  • عنصر الشجرة موجود والـOCR ماقراهوش → «غير مقروء» مش «ناقص»، وبيتطبع في سطر
    لوحده عشان يبان في التقرير وميتخبّاش.
أي فحص ما قدرش يقيس (مفيش لقطة · مفيش شجرة · OCR ماقرا حاجة) = FAIL.
"""
import os, re, subprocess, sys, tempfile, difflib

# نصوص لازم تتقرا من الصورة. ناقصة = FAIL.
# كل عنصر في القايمة إما نص واحد، أو قايمة بدائل (أي واحدة تتحقق = العنصر موجود).
# البدائل ضرورية لأن الشاشة الواحدة ليها حالات: فاضية / فيها بيانات. النص المتوقع
# لازم يكون موجود في الحالتين، وإلا الفحص بيفشل على شاشة سليمة لمجرد إن فيها بيانات.
HARD = {
    "home": ["أقسامك", "التقويم", "التذكيرات", "الملاحظات", "المشتريات", "الأسرة"],
    "sections": ["الذاكرة", "العادات", "الأهداف", "المصروفات", "التقارير", "أفراد الأسرة",
                 "ملخص الصباح", "إدارة البيانات", "قراءة نص"],
    "settings": [["الخصوصية والنسخ الاحتياطي", "الخصوصية"], "عن التطبيق والحقوق"],
    "history": ["سجل المحادثات", ["مفيش محادثات لسه", "ابدأ محادثة"]],
    "notes": ["الملاحظات", ["ملاحظة جديدة", "جديدة"]],
    "backup": ["النسخ الاحتياطي", "اقترحلي كلمة سر قوية", "المزامنة السحابية"],
    "shopping": ["قوائم المشتريات"],
    "family": ["أفراد الأسرة", "تنظيم الأسرة"],
    "docs": [["مستندات", "لسه مفيش مستندات هنا", "إضافة"]],
    "reports": ["التقارير", ["ملخص سريع", "لسه مفيش أرقام للفترة دي"], ["الإنجاز", "سجل مصروف"]],
    "search": [["البحث الذكي", "دور في كل بياناتك", "دوّر في كل بياناتك"], "البحث بيدوّر في"],
    "tasks": ["المهام"],
    "library": [
        "مكتبتي", ["دوّر على أي حاجة حفظتها", "المهام والتقويم والعادات والأهداف"],
        "الملاحظات", "المستندات", "المشتريات", "المصروفات", "الأسرة", "الذاكرة",
    ],
    "chat": ["المساعد", "مصروف", "ملاحظة", "مهمة", "تذكير"],
}
# نصوص بنحاول نقراها، ولو ماقراهاش بنقول «غير مقروء» مش «ناقص» (وجودها بيتأكد من الشجرة).
SOFT = {
    "library": [],
    "chat": ["اسأل عن يومي"],
}
# عناصر لازم تبان في الشجرة — دي بتغطي اللي الـOCR مش قادر يقراه.
TREE = {
    "library": [],
    "chat": ["اسأل عن يومي"],
}
MIN_RATIO = 0.9
MIN_COVERAGE = 0.9
SCALE = 4
PSMS = ("6", "11", "12")


def norm(s):
    s = re.sub(r'[\u064B-\u0652\u0670\u0640]', '', s)          # تشكيل وتطويل
    s = re.sub(r'[أإآٱ]', 'ا', s)
    for a, b in (('ى', 'ي'), ('ة', 'ه'), ('ؤ', 'و'), ('ئ', 'ي')):
        s = s.replace(a, b)
    s = s.translate(str.maketrans('٠١٢٣٤٥٦٧٨٩', '0123456789'))
    s = re.sub(r'[^\w\u0600-\u06FF]+', ' ', s)
    return re.sub(r'\s+', ' ', s).strip()


def prepare(path):
    """ترجيع نسختين من الصورة: عادية ومعكوسة.

    خلفية التطبيق غامقة، والنص الفاتح على غامق tesseract بيقراه أضعف بكتير من
    العكس — شاشة «المهام» كل نصوصها كانت بتطلع رموز لحد ما اتعكست. بنقرا
    الاتنين ونجمّع، فمفيش شاشة بتفشل عشان لون الخلفية.
    """
    try:
        from PIL import Image, ImageOps
    except ImportError:
        return [path]
    im = Image.open(path).convert("L")
    # اللقطات بتيجي بمقاسات مختلفة حسب نجاح `wm size` في الهارنس (٨٠٤ أو ١٠٨٠ عرض).
    # بنكبّر لحد عرض ٢٠٠٠ بكسل على الأقل، مش بعدد مرات ثابت.
    factor = max(SCALE, -(-2000 // im.width))
    factor = min(factor, 6)
    im = im.resize((im.width * factor, im.height * factor), Image.LANCZOS)
    im = ImageOps.autocontrast(im)
    variants = []
    for name, img in (("normal", im), ("inverted", ImageOps.invert(im))):
        path = tempfile.mktemp(suffix=".png")
        img.save(path)
        variants.append(path)
        # نسخة باتّساع تباين كامل (أبيض/أسود): بتقلل فرق القراية بين إصدارات
        # tesseract المختلفة، لأن الحروف بتبقى حواف حادة مش تدرجات رمادي.
        bw = tempfile.mktemp(suffix=".png")
        img.point(lambda v: 255 if v > 128 else 0).save(bw)
        variants.append(bw)
    return variants


def ocr(path):
    texts = []
    for variant in prepare(path):
        for psm in PSMS:
            out = subprocess.run(
                ["tesseract", variant, "stdout", "-l", "ara+eng", "--psm", psm],
                capture_output=True, text=True,
            )
            texts.append(out.stdout or "")
    return "\n".join(texts)


def found(phrase, lines):
    """(نسبة الشبه, مطابقة تامة؟)

    التجميع بياخد الأفضل: النص بيتجمع من كل القرايات (عادية ومعكوسة × ٣ موديلات)،
    والنص المتوقع بيتطابق لو ظهر في أي واحدة منهم — مش لازم يظهر في كلهم.
    لكن المطابقة نفسها لازم تكون **حرفية** على النص المطبَّع (تشكيل وتطويل وأشكال
    الألف/الياء/التاء المربوطة والأرقام بتتطبّع). «قريب منه» مش مطابقة: النسبة
    بتتطبع في التقرير وبس، ولو مفيش تطابق تام العنصر بيتحسب ناقص.
    """
    p = norm(phrase).replace(" ", "")
    if not p:
        return 1.0, True
    best = 0.0
    joined = [norm(l).replace(" ", "") for l in lines if norm(l)]
    for i, l in enumerate(joined):
        if p in l:
            return 1.0, True
        best = max(best, difflib.SequenceMatcher(None, p, l).ratio())
        if i + 1 < len(joined):
            two = l + joined[i + 1]
            if p in two:
                return 1.0, True
            best = max(best, difflib.SequenceMatcher(None, p, two).ratio())
    return best, False


def in_tree(phrase, xml_path):
    """العنصر موجود في الشجرة؟ (text أو content-desc) — None لو الشجرة مش موجودة."""
    if not os.path.exists(xml_path):
        return None
    xml = open(xml_path, encoding="utf-8", errors="ignore").read()
    want = norm(phrase).replace(" ", "")
    for m in re.finditer(r'<node\b[^>]*>', xml):
        tag = m.group(0)
        for attr in ("text", "content-desc"):
            v = re.search(attr + r'="([^"]*)"', tag)
            if v and want and want in norm(v.group(1)).replace(" ", ""):
                return True
    return False


MIN_MODEL_BYTES = 5_000_000  # tessdata_best للعربي ~١٢ ميجا، وموديل apt ~١.٤ ميجا


def model_ok():
    """موديل القراية لازم يكون tessdata_best، مش موديل apt الأضعف."""
    base = os.environ.get("TESSDATA_PREFIX")
    if not base:
        return True, "TESSDATA_PREFIX مش متظبّط — بنستخدم موديل النظام"
    path = os.path.join(base, "ara.traineddata")
    if not os.path.exists(path):
        return False, f"مفيش ara.traineddata في {base}"
    size = os.path.getsize(path)
    return size >= MIN_MODEL_BYTES, f"ara.traineddata {size} bytes"


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "--list":
        print(" ".join(sorted(HARD)))
        return 0
    path, screen = sys.argv[1], sys.argv[2]
    xml_path = sys.argv[3] if len(sys.argv) > 3 else f"nav_{screen}.xml"
    hard = HARD.get(screen)
    if not hard:
        print(f"{screen}\tFAIL\tمفيش نص متوقع متعرّف للشاشة دي — الفحص ماحصلش")
        return 1
    ok, model = model_ok()
    if not ok:
        print(f"{screen}\tFAIL\tموديل القراية مش tessdata_best ({model}) — الأرقام مش قابلة للمقارنة")
        return 1
    if not os.path.exists(path):
        print(f"{screen}\tFAIL\tمفيش لقطة باسم {os.path.basename(path)} — الفحص ماحصلش")
        return 1
    text = ocr(path)
    if not text.strip():
        print(f"{screen}\tFAIL\tالـOCR ماقراش أي نص من الصورة — الفحص ماحصلش")
        return 1
    lines = text.splitlines()

    missing = []
    for w in hard:
        alts = w if isinstance(w, list) else [w]
        best_r, ok = 0.0, False
        for a in alts:
            r, exact = found(a, lines)
            best_r = max(best_r, r)
            if exact:
                ok = True
                break
        if not ok:
            missing.append(f"{alts[0]}(قريب {int(best_r*100)}% مش مطابق)")
    coverage = (len(hard) - len(missing)) / len(hard)
    verdict = "PASS" if coverage >= MIN_COVERAGE else "FAIL"
    detail = f"coverage={int(coverage*100)}% ({len(hard)-len(missing)}/{len(hard)})"
    if missing:
        detail += "\tناقص: " + " · ".join(missing)

    # العناصر اللي الـOCR مش قادر يقراها: وجودها من الشجرة، ونصها «غير مقروء».
    for w in TREE.get(screen, []):
        present = in_tree(w, xml_path)
        if present is None:
            verdict = "FAIL"
            detail += f"\tالشجرة مش موجودة ({os.path.basename(xml_path)}) — وجود «{w}» مش متأكد"
        elif not present:
            verdict = "FAIL"
            detail += f"\t«{w}» مش في الشجرة"
        else:
            r, exact = found(w, lines)
            if exact:
                detail += f"\t«{w}» موجود في الشجرة ومقروء في الصورة"
            else:
                detail += f"\t«{w}» موجود في الشجرة — غير مقروء في الصورة (قريب {int(r*100)}%) مش ناقص"

    print(f"{screen}\t{verdict}\t{detail}")
    return 0 if verdict == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
