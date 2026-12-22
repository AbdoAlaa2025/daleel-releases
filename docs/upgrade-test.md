# اختبار «التحديث بيتثبت فوق النسخة القديمة» (upgrade test)

المشكلة اللي بيمنعها: نسخة بتطلع للمستخدم وبترفض تتثبت فوق اللي عنده
(«الحزمة خاطئة» / INSTALL_FAILED_UPDATE_INCOMPATIBLE) — والسبب الغالب مفتاح توقيع
مختلف أو versionCode مش أكبر. الاختبار ده بيثبت الترقية **على جهاز حقيقي** قبل النشر.

## المدخل الجديد في الـworkflow

`.github/workflows/apk-smoke.yml` — مدخل اختياري اسمه **`apk_url_prev`**:

```yaml
      apk_url_prev:
        description: "لينك نسخة أقدم — لو اتحط، الرن بيتأكد إن الجديدة بتتثبت فوقها"
        required: false
        default: ""
```

وفي خطوة التنزيل:

```yaml
          if [ -n "$PREV_URL" ]; then curl -fsSL -o app-prev.apk "$PREV_URL"; ls -l app-prev.apk; fi
```

## اللي بيعمله `ci/smoke.sh`

لو `app-prev.apk` موجود، بيحل محل التثبيت العادي:

```bash
adb install -r app-prev.apk  || { echo "PREV INSTALL FAILED"; exit 1; }
echo "before: $(adb shell dumpsys package "$PKG" | grep -m1 versionName)"
adb install -r app.apk       || { echo "UPGRADE INSTALL FAILED"; exit 1; }
echo "after:  $(adb shell dumpsys package "$PKG" | grep -m1 versionName)"
```

**بيفشل الرن لو:** القديمة مش بتتثبت، أو الجديدة مش بتتثبت فوقها.
**بينجح لما:** `before: versionName=<القديمة>` و`after: versionName=<الجديدة>`.

## إزاي تستخدمه

1. انشر الـAPK الجديد كـrelease asset (جيتهاب) — محتاج لينك مباشر للاتنين.
2. Dispatch على `apk-smoke`:
   ```json
   {"ref":"main","inputs":{
     "apk_url":"https://…/AiCommunity-0.32.85.apk",
     "apk_url_prev":"https://…/AiCommunity-0.32.84.apk",
     "package_name":"com.aladdinadv.aicommunity",
     "walk":"tap:يلا نبدأ;tap:تخطي;tap:الوضع العادي;screen:about",
     "expect":"0.32.85","label":"upgrade-84-to-85"}}
   ```
3. شوف اللوج: لازم تلاقي `Success` مرتين و`before`/`after` بالنسختين الصح.

## نسخه لتطبيق تاني

1. انسخ المدخل `apk_url_prev` + سطر التنزيل لـworkflow التطبيق.
2. انسخ بلوك الترقية في أول `smoke.sh` بدل `adb install -r app.apk`.
3. غيّر `PKG` بس. مفيش أي حاجة تانية بتتغير.

## حاجات لازم تتأكد منها كمان (الاختبار مش بيغطيها)

- **نفس مفتاح التوقيع** في النسختين (`apksigner verify --print-certs`).
- **versionCode أكبر** من اللي على الجهاز (مش versionName).
- **minSdk** مش أعلى من أندرويد الجهاز.
