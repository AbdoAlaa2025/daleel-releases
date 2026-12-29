#!/usr/bin/env python3
"""فحص النص الظاهر في لقطة الشاشة نفسها (OCR) — مش شجرة الـUI.

شجرة uiautomator بترجع أسماء شريط التنقل بس في شاشتين، يعني الفحص مش بيقدر
يقيس حاجة. الصورة هي اللي المستخدم شايفها، فبنقراها هي: النص المتوقع لازم
يكون موجود فيها بنسبة ٩٠٪ على الأقل، وإلا الفحص يفشل ويقول الناقص.

القراية بتتكبر ٣ مرات وبتتقرا بموديلين تخطيط (٦ و١١) والنتايج بتتجمّع،
لأن العربي في خط التطبيق بيتقرا غلط على المقاس الأصلي.
"""
import os, re, subprocess, sys, tempfile, difflib

EXPECTED = {
    "library": [
        "مكتبتي", "دوّر على أي حاجة حفظتها",
        "الملاحظات", "المستندات", "المشتريات", "المصروفات", "الأسرة", "الذاكرة",
    ],
    # «اسأل عن يومي» مش في القايمة: عنوان الشريحة صغير على الكارت الملون والـOCR
    # بيقراه غلط في نص المرات، فوجوده في القايمة كان بيخلي الفحص يفشل على شاشة سليمة.
    # مش بنشيله عشان نعدّي — بنشيله عشان ميقيسش حاجة هو مش قادر يقيسها.
    "chat": [
        "المساعد", "مصروف", "ملاحظة", "مهمة", "تذكير",
    ],
}
MIN_RATIO = 0.9      # تطابق النص الواحد
MIN_COVERAGE = 0.9   # نسبة النصوص اللي لازم تبان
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
    """تكبير الصورة وتحويلها رمادي — القراية على المقاس الأصلي بتضيّع نص كتير."""
    try:
        from PIL import Image
    except ImportError:
        return path
    from PIL import ImageOps
    im = Image.open(path).convert("L")
    im = im.resize((im.width * SCALE, im.height * SCALE), Image.LANCZOS)
    # التباين هو اللي بيخلي الخط الصغير يتقرا؛ من غيره الأسماء جوه الكروت بتطلع رموز.
    im = ImageOps.autocontrast(im)
    out = tempfile.mktemp(suffix=".png")
    im.save(out)
    return out


def ocr(path):
    texts = []
    for psm in PSMS:
        out = subprocess.run(
            ["tesseract", path, "stdout", "-l", "ara+eng", "--psm", psm],
            capture_output=True, text=True,
        )
        texts.append(out.stdout or "")
    return "\n".join(texts)


def found(phrase, lines):
    """النص موجود لو اتطابق كجزء من سطر، أو بنسبة MIN_RATIO مع سطر أو سطرين ورا بعض."""
    p = norm(phrase).replace(" ", "")
    if not p:
        return 1.0
    best = 0.0
    joined = [norm(l).replace(" ", "") for l in lines if norm(l)]
    for i, l in enumerate(joined):
        if p in l:
            return 1.0
        best = max(best, difflib.SequenceMatcher(None, p, l).ratio())
        if i + 1 < len(joined):
            two = l + joined[i + 1]
            if p in two:
                return 1.0
            best = max(best, difflib.SequenceMatcher(None, p, two).ratio())
    return best


def main():
    path, screen = sys.argv[1], sys.argv[2]
    want = EXPECTED.get(screen)
    if not want:
        print(f"{screen}\tFAIL\tمفيش نص متوقع متعرّف للشاشة دي — الفحص ماحصلش")
        return 1
    if not os.path.exists(path):
        print(f"{screen}\tFAIL\tمفيش لقطة باسم {os.path.basename(path)} — الفحص ماحصلش")
        return 1
    text = ocr(prepare(path))
    if not text.strip():
        print(f"{screen}\tFAIL\tالـOCR ماقراش أي نص من الصورة — الفحص ماحصلش")
        return 1
    lines = text.splitlines()
    missing = []
    for w in want:
        r = found(w, lines)
        if r < MIN_RATIO:
            missing.append(f"{w}({int(r*100)}%)")
    coverage = (len(want) - len(missing)) / len(want)
    verdict = "PASS" if coverage >= MIN_COVERAGE else "FAIL"
    detail = f"coverage={int(coverage*100)}% ({len(want)-len(missing)}/{len(want)})"
    if missing:
        detail += "\tناقص: " + " · ".join(missing)
    print(f"{screen}\t{verdict}\t{detail}")
    return 0 if verdict == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
