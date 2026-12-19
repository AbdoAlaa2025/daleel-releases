# تجربة أي تطبيق على محاكي حقيقي — ٥ خطوات

الـworkflow هنا (`.github/workflows/apk-smoke.yml`) بياخد أي APK عام، يثبّته على محاكي أندرويد
حقيقي على GitHub (KVM)، يفتحه، يمشي الشاشات اللي تطلبها، ويطلّع سكرين شوت لكل شاشة + logcat
كـartifact. الريبو **عام** عشان دقايق Actions تبقى مجانية — مفيش أي سر أو مفتاح جوه الـworkflow.

## الخطوات

1. **انسخ الملف**: `.github/workflows/apk-smoke.yml` من الريبو ده لريبو **عام** عندك (مش خاص — الخاص بياخد من دقايق الحساب).
2. **ارفع الـAPK في مكان عام** وخد اللينك المباشر (raw.githubusercontent.com أو موقع التحميل بتاع التطبيق).
3. من تبويب **Actions** → `apk-smoke` → **Run workflow** واملأ:
   - `apk_url`: اللينك المباشر للـAPK.
   - `package_name`: زي `com.aladdinadv.daleel`.
   - `walk`: الشاشات اللي عايز تمشيها، مفصولة بـ`;` — كل خطوة إما `tap:نص الزرار` أو أمر adb خام (زي `input keyevent KEYCODE_BACK`).
   - `label`: اسم يميّز الـartifact.
4. **استنى ٥–٨ دقايق**، بعدين نزّل الـartifact: فيه `00-launch.png` و`01-step.png`… و`logcat.txt` و`crash.txt`.
5. **بص على الصور بنفسك** — الصورة هي الدليل. لو `crash.txt` فيه `FATAL EXCEPTION` أو الـprocess مش شغال، النسخة **مش** متجربة ناجحة.

## مثال مشوار دَلِيل

```
apk_url:  https://raw.githubusercontent.com/AbdoAlaa2025/daleel-releases/main/apk/daleel-1.0.75-test.apk
package_name: com.aladdinadv.daleel
walk: tap:التالي; tap:التالي; tap:التالي; tap:التالي; input keyevent KEYCODE_BACK
```

## خطوات الدوس: نص أو إحداثيات

- `tap:النص` بتشتغل مع التطبيقات العادية (Views/Compose) اللي بتحط نص على الشاشة.
- **`tap:النص` مش بتنفع مع التطبيقات اللي بترسم على SurfaceView** (زي Godot/Unity). المحتوى كله جوّه سطح واحد، فـ`uiautomator dump` مش شايف أي نص والحقل فاضي. مع الألعاب استخدم `xy:X,Y` بس.
- `xy:X,Y` بتدوس على إحداثيات الشاشة مباشرة، وشغالة مع أي تطبيق. خد الإحداثيات من صورة سكرين شوت سابقة.
- قبل كل لقطة بنستنى الشاشة تهدى (`wait_idle`)، وأول لقطة بتستنى التطبيق يرسم فعلًا.

## معالج الرسوم (emulator_gpu)

- `swiftshader_indirect` (الافتراضي): بيرسم الـUI بس، ومش بيرسم المشهد الثري دي في الألعاب (بيبان كمساحة بيضا).
- **`angle_indirect` مطلوب لأي تطبيق 3D** (ألعاب Godot/Unity وغيرها) عشان المشهد يظهر.
- `host` بيستخدم كرت الرسوم بتاع السيرفر لو متاح.

## اتجاه الشاشة (rotation)

- `rotation: 0` (افتراضي) = portrait، `rotation: 1` = landscape.
- الاتجاه بيتثبت **قبل** اللانش. لو الشاشة لفت بعد ما التطبيق فتح، الأكتيفيتي بتتعاد وبيبان كأن التطبيق مات (في الألعاب: `onDestroy` + `Force quitting` + SIGKILL) — وده سباق مع اللف، مش عيب في التطبيق.

## قواعد
- متحطش أي مفتاح توقيع أو توكن في الريبو أو في الـworkflow.
- متشغّلوش على كل push — بالإيد بس.
- `timeout-minutes: 15` سقف زمني؛ لو المحاكي اتأخر أكتر من كده الـjob بيتقفل.
