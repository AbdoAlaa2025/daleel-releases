#!/usr/bin/env bash
# اختبار ترقية: قديمة → ٥ مهام → الجديدة فوقها. يطبع أرقام إصدار القاعدة قبل وبعد،
# ويصوّر: لستة المهام، تفاصيل مهمة من الخمسة القديمة، ونافذة التعديل (خيار التكرار).
set -u

PKG="${PKG:-com.aladdinadv.aicommunity}"
DBN="${DBN:-aic_main.db}"
DB="/data/data/$PKG/databases/$DBN"

adb root >/dev/null 2>&1 || true
sleep 4
adb wait-for-device
adb shell settings put global window_animation_scale 0 || true
adb shell settings put global transition_animation_scale 0 || true
adb shell settings put global animator_duration_scale 0 || true
# مقاس الشاشة والكثافة مثبّتين قبل أي تشغيل: من غير كده اللقطات بتيجي ٨٠٤ مرة
# و١٠٨٠ مرة، ونسبة تغطية OCR في رن مش قابلة للمقارنة بالرن اللي بعده.
SHOT_W=1080
SHOT_H=1920
SHOT_DENSITY=420
adb shell wm size "${SHOT_W}x${SHOT_H}" || true
adb shell wm density "$SHOT_DENSITY" || true
GOT_SIZE=$(adb shell wm size | tr -d '\r' | grep -o '[0-9]*x[0-9]*' | tail -1)
GOT_DENSITY=$(adb shell wm density | tr -d '\r' | grep -o '[0-9]\+' | tail -1)
echo "screen: size=$GOT_SIZE density=$GOT_DENSITY (المطلوب ${SHOT_W}x${SHOT_H} / $SHOT_DENSITY)"
if [ "$GOT_SIZE" != "${SHOT_W}x${SHOT_H}" ] || [ "$GOT_DENSITY" != "$SHOT_DENSITY" ]; then
  echo "FAIL: مقاس الشاشة أو الكثافة ماتثبتوش — أي لقطة بعد كده مش قابلة للمقارنة، فالتشغيل بيقف هنا"
  exit 1
fi

# دوسة على أول عنصر فيه النص (text أو content-desc) — نفس فكرة هارنس الشاشات
tap_text() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
  adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1
  local xy
  xy=$(python3 - "$1" <<'PY'
import re, sys, io
want = sys.argv[1]
try:
    s = io.open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
except Exception:
    sys.exit(0)
for attr in ('text', 'content-desc'):
    for node in re.finditer(r'<node\b[^>]*>', s):
        tag = node.group(0)
        m = re.search(attr + r'="([^"]*)"', tag)
        if not m or want not in m.group(1):
            continue
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
        if not b:
            continue
        # خانة الكتابة نفسها بتحتوي النص اللي كتبناه — الدوس عليها بيعيد المؤشر
        # مكانه بدل ما يفتح النتيجة. بنتخطاها وندوس على النتيجة.
        cls = re.search(r'class="([^"]*)"', tag)
        if cls and 'EditText' in cls.group(1):
            continue
        print((int(b.group(1)) + int(b.group(3))) // 2, (int(b.group(2)) + int(b.group(4))) // 2)
        raise SystemExit(0)
PY
)
  if [ -n "$xy" ]; then adb shell input tap $xy; echo "tap '$1' at $xy"; else echo "NOT FOUND: $1"; fi
}


# استنى لحد ما النص يظهر في شجرة الشاشة. أول dump بعد ما التطبيق يفتح بيرجع
# فاضي أو بيسيب الملف القديم، فالدوسة كانت بتروح على شاشة تانية — ده اللي خلّى
# خطوة الملاحظات تفشل في رن 52737748408 رغم إن الشاشة كانت مفتوحة صح.
wait_text() {
  local want="$1" tries="${2:-10}" i
  for i in $(seq 1 "$tries"); do
    adb shell uiautomator dump /sdcard/w.xml >/dev/null 2>&1
    adb pull /sdcard/w.xml /tmp/w.xml >/dev/null 2>&1
    if grep -qF "$want" /tmp/w.xml 2>/dev/null; then echo "wait_text: '$want' ظهر بعد ${i} محاولة"; return 0; fi
    sleep 2
  done
  echo "NOT FOUND (wait_text): $want"; return 1
}


# قاعدة: أي خطوة بتدخل على شاشة لازم تدخل من نفس المسار اللي المستخدم بيدخل منه.
# الراوت المباشر (--es screen) بيتخطى الشاشة اللي قبلها، وأي حاجة بتتسجل وقت رسم
# تلك الشاشة مش هتتسجل — ده اللي خلّى اختبار قوائم المشتريات «يفشل» في حاجة
# المستخدم بيعملها عادي. فكل استخدام ليه بيتطبع في اللوج كـ«تجاوز» صريح.
OVERRIDES=0
direct_route() {
  OVERRIDES=$((OVERRIDES + 1))
  echo "تجاوز #$OVERRIDES: فتح الراوت '$1' مباشرة — مش مسار المستخدم"
  adb shell am force-stop "$PKG"; sleep 1
  adb shell am start -n "$PKG/.MainActivity" --es screen "$1" >/dev/null 2>&1; sleep 4
}


# الشاشات الفاضية فيها رسمة بتتحرك، فـuiautomator بيرجع شجرة فاضية (شوفناها في
# الملاحظات وقوائم المشتريات). بنضرب مكان زرار «إضافة» بالإحداثيات — والزرار
# مش في نفس المكان في كل شاشة، فبنجرب المكانين وبنأكد بظهور أول حقل في شاشة التحرير.
tap_empty_state_add() {
  local verify="$1"
  adb shell input tap $((SHOT_W / 2)) $((SHOT_H * 309 / 1000)); sleep 3
  if wait_text "$verify" 4 >/dev/null 2>&1; then echo "دوسة «إضافة» وصلت (309)"; return 0; fi
  echo "الدوسة على 309 ماجابتش شاشة التحرير — بنجرب 402"
  adb shell input tap $((SHOT_W / 2)) $((SHOT_H * 402 / 1000)); sleep 3
  if wait_text "$verify" 6 >/dev/null 2>&1; then echo "دوسة «إضافة» وصلت (402)"; return 0; fi
  echo "FAIL: الدوسة على «إضافة» ماجابتش شاشة التحرير (شافت «$verify»؟ لأ)"
  return 1
}

shot() { adb shell screencap -p "/sdcard/$1.png" >/dev/null 2>&1; adb pull "/sdcard/$1.png" "$1.png" >/dev/null 2>&1; echo "shot $1"; }

echo "== 1) تثبيت القديمة"
adb install -r old.apk
adb shell am start -n "$PKG/.MainActivity" >/dev/null
# مش بنفترض اسم ملف القاعدة: بنبص على مجلد databases وناخد اللي التطبيق عمله فعلًا.
# افتراض الاسم هو اللي خلّى الفحص يقول «no such table: tasks» من غير ما يقول ليه.
adb shell "ls -la /data/data/$PKG/databases/" 2>&1 | head -10
FOUND_DB=""
for i in $(seq 1 18); do
  NAMES=$(adb shell "ls /data/data/$PKG/databases/ 2>/dev/null" | tr -d '\r' | grep '\.db$' | head -5)
  if [ -n "$NAMES" ]; then
    if echo "$NAMES" | grep -qx "$DBN"; then FOUND_DB="$DBN"; else FOUND_DB=$(echo "$NAMES" | head -1); fi
    echo "db_created_after: $((i*5))s → $FOUND_DB"
    break
  fi
  if [ $((i % 3)) -eq 0 ]; then adb shell am start -n "$PKG/.MainActivity" >/dev/null 2>&1 || true; fi
  sleep 5
done
if [ -z "$FOUND_DB" ]; then
  echo "FAIL: مفيش أي ملف .db في مجلد قواعد النسخة القديمة بعد ٩٠ ثانية — الفحص ماحصلش"
  echo "--- محتوى مجلد البيانات:"
  adb shell "ls -la /data/data/$PKG/ ; ls -la /data/data/$PKG/databases/ 2>&1" 2>&1 | head -20
  adb logcat -d -t 800 > old_app_logcat.txt 2>/dev/null || true
else
  DB="/data/data/$PKG/databases/$FOUND_DB"
  echo "db_in_use: $DB"
fi
adb shell am force-stop "$PKG"
sleep 2
echo "old_installed: $(adb shell dumpsys package "$PKG" | grep -m1 versionName | tr -d '\r')"

echo "== 2) سحب القاعدة وحقن ٥ مهام"
adb pull "$DB" db_before.db
python3 ci/db_check.py db_before.db insert

echo "== 3) إرجاع القاعدة بنفس المالك"
UID_APP=$(adb shell stat -c %u "$DB" | tr -d '\r')
adb push db_before.db "/data/data/$PKG/databases/tmp.db" >/dev/null
adb shell "mv /data/data/$PKG/databases/tmp.db $DB && chown $UID_APP:$UID_APP $DB"

echo "== 4) تثبيت الجديدة فوق القديمة"
adb install -r new.apk
echo "new_installed: $(adb shell dumpsys package "$PKG" | grep -m1 versionName | tr -d '\r')"
adb shell am start -n "$PKG/.MainActivity" >/dev/null
sleep 16
shot after_upgrade_launch

echo "== 4b) لستة المهام (٥ مهام قديمة بعد الترقية)"
adb shell am force-stop "$PKG"; sleep 1
adb shell am start -n "$PKG/.MainActivity" --es screen tasks >/dev/null
sleep 6
# دايلوج إذن الإشعارات بيغطي الشاشة ويبوّظ الدوسات اللي بعده
tap_text "مش دلوقتي"
sleep 2
shot after_upgrade_tasks

echo "== 4c) تفاصيل مهمة قديمة (repeat فاضي — لازم تفتح عادي)"
tap_text "UpgradeTest2"
sleep 4
shot task_detail_old

echo "== 4d) نافذة تعديل المهمة: خيار التكرار (من شاشة التفاصيل)"
tap_text "تعديل"
sleep 3
shot task_edit_repeat
tap_text "التكرار"
sleep 2
shot repeat_menu
adb shell input keyevent 4 >/dev/null 2>&1 || true
sleep 1

echo "== 4e) مهمة متكررة: نقفلها ونشوف الجديدة"
adb shell am force-stop "$PKG"; sleep 1
adb shell am start -n "$PKG/.MainActivity" --es screen tasks >/dev/null
sleep 5
tap_text "UpgradeTest2"
sleep 3
tap_text "تعديل"
sleep 2
tap_text "التكرار"
sleep 2
tap_text "كل يوم"
sleep 2
tap_text "احفظ"
sleep 3
shot recurring_before_done
tap_text "تم"
sleep 4
shot recurring_after_done
# اللستة بعد الإغلاق: القديمة مكتملة والنسخة الجديدة جنبها
adb shell am force-stop "$PKG"; sleep 1
adb shell am start -n "$PKG/.MainActivity" --es screen tasks >/dev/null
sleep 5
tap_text "مش دلوقتي"
sleep 1
tap_text "الكل"
sleep 3
shot list_after_recurring
# نزّل لآخر القايمة: آخر كارت لازم يطلع فوق زرار الإضافة العايم
for i in 1 2 3 4; do adb shell input swipe 540 1600 540 500 250; sleep 1; done
sleep 2
shot list_bottom
# الرئيسية: قسم البلاغات لازم يبان — لازم force-stop الأول، لأن --es screen بتتحسب عند الفتح البارد بس
adb shell am force-stop "$PKG"; sleep 1
adb shell am start -n "$PKG/.MainActivity" --es screen home >/dev/null; sleep 4
# نزّل لآخر الشاشة: كارت البلاغات آخر عنصر في الرئيسية
for i in 1 2 3 4 5 6 7 8; do adb shell input swipe 540 1500 540 500 250; sleep 1; done
sleep 2
# الدليل النصي: شجرة الواجهة بتقول إن الكارت اترسم فعلًا، مش بس اللقطة
adb shell uiautomator dump /sdcard/home.xml >/dev/null 2>&1
adb pull /sdcard/home.xml home.xml >/dev/null 2>&1
if grep -q "بلاغاتك" home.xml 2>/dev/null; then echo "HOME_CARD found"; else echo "HOME_CARD missing"; fi
grep -o 'text="[^"]*"' home.xml 2>/dev/null | grep -i "بلاغ\|مفيش بلاغات\|آخر بلاغ\|اتبعت" | head -5
shot home_reports

# ---- فحص شريط التنقل: آخر عنصر في كل شاشة لازم يبان كامل فوقه ----
echo "== 6) فحص شريط التنقل"
: > nav_report.txt
for s in home sections library settings chat history tasks notes backup shopping family docs reports search; do
  adb shell am force-stop "$PKG"; sleep 1
  adb shell am start -n "$PKG/.MainActivity" --es screen "$s" >/dev/null 2>&1; sleep 4
  for i in 1 2 3 4 5 6 7 8; do adb shell input swipe 540 1500 540 500 250; sleep 1; done
  sleep 2
  adb shell uiautomator dump /sdcard/nav.xml >/dev/null 2>&1
  adb pull /sdcard/nav.xml "nav_$s.xml" >/dev/null 2>&1
  # الـdump بيفشل أحيانًا وهو لسه بيرسم — محاولة تانية قبل ما نحكم
  tries=0
  while ! grep -q "<node" "nav_$s.xml" 2>/dev/null && [ $tries -lt 4 ]; do
    tries=$((tries+1)); sleep 5
    timeout 25 adb shell uiautomator dump --compressed /sdcard/nav.xml >/dev/null 2>&1 || timeout 25 adb shell uiautomator dump /sdcard/nav.xml >/dev/null 2>&1
    adb pull /sdcard/nav.xml "nav_$s.xml" >/dev/null 2>&1
  done
  python3 ci/nav_check.py "nav_$s.xml" "$s" >> nav_report.txt 2>&1 || true
  shot "nav_$s"
  # إثبات النسخة التلقائية: بندوس زرارها على الشاشة ونشوف الملف اتعمل فعلًا على الجهاز.
  # من غير الخطوة دي النسخة التلقائية كانت «متحققة بالمنطق بس» — مش حاجة حقيقية.
  if [ "$s" = "backup" ]; then
    adb shell input swipe 540 1500 540 700 250; sleep 1
    tap_text "اعملها دلوقتي"
    sleep 4
    AUTO_LIST=$(adb shell "ls /data/data/$PKG/files/auto-backup/ 2>/dev/null" | tr -d '\r')
    AUTO_N=$(echo "$AUTO_LIST" | grep -c 'aicbackup')
    if [ "$AUTO_N" -ge 1 ]; then
      echo "AUTOBACKUP PASS: $AUTO_N ملف — $(echo "$AUTO_LIST" | head -1)"
    else
      echo "AUTOBACKUP FAIL: مفيش ملف نسخة تلقائية في /data/data/$PKG/files/auto-backup/"
    fi
    shot nav_backup_after
  fi
done
cat nav_report.txt
adb shell am force-stop "$PKG"; sleep 2

echo "== 4f) شاشات الإضافة والتأكيد (ماكانتش بتتصوّر خالص)"
# دي شاشات فيها أزرار خطيرة (حذف/استبدال) ومحدش شافها في أي رن. بنفتحها ونصوّرها.
adb shell am force-stop "$PKG"; sleep 1
adb shell am start -n "$PKG/.MainActivity" --es screen tasks >/dev/null 2>&1; sleep 5
wait_text "إضافة" 15
tap_text "إضافة"
sleep 3
shot ui_task_editor
# لازم ندوس على خانة الاسم الأول — input text بيكتب في المكان اللي عليه focus،
# ومن غير الدوسة الكلام بيروح في الفراغ والمهمة بتتحفظ فاضية (والتطبيق بيرفضها).
tap_text "اسم المهمة"
sleep 1
adb shell input text "CheckUI" >/dev/null 2>&1; sleep 1
shot ui_task_editor_filled
# الكيبورد مفتوح دلوقتي. النافذة القديمة كانت بتغطي «حفظ»؛ الشاشة الكاملة المفروض
# تسيبه ظاهر فوق الكيبورد. بنصوّر وبندوس «حفظ» من غير ما نقفل الكيبورد خالص.
shot ui_task_editor_kb_open
adb shell uiautomator dump /sdcard/kb.xml >/dev/null 2>&1; adb pull /sdcard/kb.xml /tmp/kb.xml >/dev/null 2>&1
KB_STATE=$(adb shell dumpsys input_method | tr -d '\r' | grep -o 'mInputShown=true' | head -1)
if [ -f /tmp/kb.xml ] && grep -q 'text="حفظ"' /tmp/kb.xml; then
  echo "KB_SAVE_PROOF PASS: «حفظ» في شجرة الشاشة والكيبورد مفتوح (${KB_STATE:-mInputShown غير معروف})"
else
  echo "KB_SAVE_PROOF FAIL: «حفظ» مش في شجرة الشاشة والكيبورد مفتوح"
fi
tap_text "حفظ"
sleep 3
shot ui_after_save
# المهمة الجديدة مش بالضرورة أول القايمة (الترتيب الافتراضي مش بالأحدث)،
# فبندوّر عليها بالبحث بدل ما نفترض إنها ظاهرة. «NOT FOUND» هنا كان معناه
# إنها تحت الشاشة، مش إن الحفظ فشل.
tap_text "بحث…"
sleep 1
adb shell input text "CheckUI" >/dev/null 2>&1; sleep 2
adb shell input keyevent 4; sleep 1
shot ui_search_result
tap_text "CheckUI"
sleep 3
shot ui_task_detail
tap_text "مسح المهمة"
sleep 2
shot ui_delete_confirm
tap_text "إلغاء"
sleep 2
shot ui_after_cancel

echo "== 4g) شاشة الملاحظات — الكومبوننت المشترك (إثبات واحد بدل سبعة)"
# كل الشاشات اللي بتستخدم CrudScreen بقت على نفس شاشة التحرير. المهام اتجرّبت،
# والملاحظات بتجرّب هنا لأنها الحالة اللي فيها حاجة زيادة: عدّاد الكلمات و«للسلة».
# قايمة الملاحظات الفاضية فيها رسمة بتتحرك، فـuiautomator مابيوصلش لحالة سكون
# وdump بيرجع فاضي (اتأكدنا مرتين: الشاشة مفتوحة و«إضافة» ظاهر في اللقطة ومكشنة
# الشجرة مش شايفاه). فبنفتح شاشة الإضافة من الراوت مباشرة: `edit:notes:` من غير id
# = وضع الإضافة، ونفس الشاشة اللي بيوصلها زرار «إضافة».
adb shell am force-stop "$PKG"; sleep 1
adb shell am start -n "$PKG/.MainActivity" --es screen "edit:notes:" >/dev/null 2>&1; sleep 5
wait_text "العنوان" 15
shot ui_note_editor
shot ui_note_editor
tap_text "العنوان"; sleep 1
adb shell input text "CheckNote" >/dev/null 2>&1; sleep 1
tap_text "المحتوى"; sleep 1
adb shell input text "TestBody" >/dev/null 2>&1; sleep 1
shot ui_note_editor_kb_open
adb shell uiautomator dump /sdcard/kbn.xml >/dev/null 2>&1; adb pull /sdcard/kbn.xml /tmp/kbn.xml >/dev/null 2>&1
KB_NOTE=$(adb shell dumpsys input_method | tr -d '\r' | grep -o 'mInputShown=true' | head -1)
if [ -f /tmp/kbn.xml ] && grep -q 'text="حفظ"' /tmp/kbn.xml; then
  echo "KB_SAVE_PROOF_NOTE PASS: «حفظ» في شجرة شاشة الملاحظة والكيبورد مفتوح (${KB_NOTE:-غير معروف})"
else
  echo "KB_SAVE_PROOF_NOTE FAIL: «حفظ» مش في شجرة شاشة الملاحظة والكيبورد مفتوح"
fi
if [ -f /tmp/kbn.xml ] && grep -q 'كلمات' /tmp/kbn.xml; then
  echo "WORDS_PROOF PASS: عدّاد الكلمات ظاهر في شاشة الملاحظة"
else
  echo "WORDS_PROOF FAIL: عدّاد الكلمات مش ظاهر"
fi
tap_text "حفظ"; sleep 3
shot ui_note_saved
# «للسلة» مابيبانش غير في وضع التعديل. بندخل على الملاحظة اللي اتكتبت من الراوت
# مباشرة (الـid من القاعدة) بدل ما ندوّر على كارت في قايمة فيها رسمة متحركة.
adb pull "$DB" /tmp/note.db >/dev/null 2>&1
NOTE_ID=$(python3 - /tmp/note.db <<'PY'
import sqlite3, sys
try:
    c = sqlite3.connect(sys.argv[1])
    r = c.execute("select max(id) from notes where title like '%CheckNote%'").fetchone()
    print(r[0] if r and r[0] else "")
except Exception:
    print("")
PY
)
echo "note id: ${NOTE_ID:-مفيش}"
if [ -n "$NOTE_ID" ]; then
  adb shell am force-stop "$PKG"; sleep 1
  adb shell am start -n "$PKG/.MainActivity" --es screen "edit:notes:$NOTE_ID" >/dev/null 2>&1; sleep 5
  wait_text "للسلة" 10
  shot ui_note_edit
  adb shell uiautomator dump /sdcard/kbe.xml >/dev/null 2>&1; adb pull /sdcard/kbe.xml /tmp/kbe.xml >/dev/null 2>&1
  if [ -f /tmp/kbe.xml ] && grep -q 'للسلة' /tmp/kbe.xml; then
    echo "TRASH_LABEL_PROOF PASS: «للسلة» ظاهر في وضع التعديل"
  else
    echo "TRASH_LABEL_PROOF FAIL: «للسلة» مش ظاهر في وضع التعديل"
  fi
  tap_text "إلغاء"; sleep 2
  shot ui_note_after_cancel
else
  echo "TRASH_LABEL_PROOF FAIL: مفيش id للملاحظة، فمش قادرين نفتح وضع التعديل"
fi

echo "== 4h) إثبات مستقل للشاشات الأربعة الباقية على نفس المحرر (أحداث · أسرة · مصروفات · قوائم تسوق)"
# كل واحدة بتتفتح من الراوت مباشرة (edit:<table>: من غير id = وضع الإضافة)،
# وبنصوّرها والكيبورد مفتوح، وبنأكد إن «حفظ» و«إلغاء» في الشجرة، وبعد الحفظ
# بنقارن أعلى id في الجدول قبل وبعد — دليل إن الحفظ وصل للقاعدة مش بس الشاشة قفلت.
for T in events family expenses shopping_lists; do
  adb shell am force-stop "$PKG"; sleep 1
  if [ "$T" = "shopping_lists" ]; then
    # قوائم المشتريات موديولها مش في modules() — بيتسجل وقت رسم الشاشة نفسها.
    # فالراوت المباشر `edit:shopping_lists:` مابيلاقيهوش وبيرجع فورًا (شوفناها في
    # رن 52930118157: الشاشة طلعت الرئيسية). فبندخل من القايمة → «إضافة» زي المستخدم.
    adb shell am start -n "$PKG/.MainActivity" --es screen shopping >/dev/null 2>&1; sleep 4
    tap_empty_state_add "اسم القائمة"
  else
    direct_route "edit:$T:"
  fi
  wait_text "حفظ" 10 >/dev/null
  shot "ui_${T}_editor"
  adb pull "$DB" /tmp/pre_$T.db >/dev/null 2>&1
  BEFORE=$(python3 - /tmp/pre_$T.db "$T" <<'PY'
import sqlite3, sys
try:
    print(sqlite3.connect(sys.argv[1]).execute("select coalesce(max(id),0) from " + sys.argv[2]).fetchone()[0])
except Exception:
    print("err")
PY
)
  adb shell input tap $((SHOT_W / 2)) $((SHOT_H * 185 / 1000)); sleep 1
  adb shell input text "Check$T" >/dev/null 2>&1; sleep 1
  shot "ui_${T}_editor_kb"
  adb shell uiautomator dump /sdcard/kb_$T.xml >/dev/null 2>&1; adb pull /sdcard/kb_$T.xml /tmp/kb_$T.xml >/dev/null 2>&1
  if grep -q 'text="حفظ"' /tmp/kb_$T.xml 2>/dev/null; then echo "KB_SAVE_PROOF_$T PASS"; else echo "KB_SAVE_PROOF_$T FAIL"; fi
  if grep -q 'text="إلغاء"' /tmp/kb_$T.xml 2>/dev/null; then echo "CANCEL_TOP_PROOF_$T PASS"; else echo "CANCEL_TOP_PROOF_$T FAIL"; fi
  tap_text "حفظ"; sleep 3
  shot "ui_${T}_after_save"
  adb pull "$DB" /tmp/post_$T.db >/dev/null 2>&1
  AFTER=$(python3 - /tmp/post_$T.db "$T" <<'PY'
import sqlite3, sys
try:
    print(sqlite3.connect(sys.argv[1]).execute("select coalesce(max(id),0) from " + sys.argv[2]).fetchone()[0])
except Exception:
    print("err")
PY
)
  if [ -n "$AFTER" ] && [ "$AFTER" != "err" ] && [ "$AFTER" != "$BEFORE" ]; then
    echo "SCREEN_SAVE_PROOF_$T PASS ($BEFORE → $AFTER)"
  else
    echo "SCREEN_SAVE_PROOF_$T FAIL ($BEFORE → $AFTER)"
  fi
done

echo "== 4i) عناصر قائمة المشتريات (ShoppingDetails) — من القايمة لداخل القائمة"
adb shell am force-stop "$PKG"; sleep 1
adb shell am start -n "$PKG/.MainActivity" --es screen shopping >/dev/null 2>&1; sleep 4
wait_text "Checkshopping_lists" 10 >/dev/null
tap_text "Checkshopping_lists"; sleep 3
tap_empty_state_add "العنصر"
shot ui_shopping_items_editor
adb pull "$DB" /tmp/pre_items.db >/dev/null 2>&1
BEFORE_I=$(python3 - /tmp/pre_items.db <<'PY'
import sqlite3, sys
try:
    print(sqlite3.connect(sys.argv[1]).execute("select coalesce(max(id),0) from shopping_items").fetchone()[0])
except Exception:
    print("err")
PY
)
adb shell input tap $((SHOT_W / 2)) $((SHOT_H * 185 / 1000)); sleep 1
adb shell input text "Checkitem" >/dev/null 2>&1; sleep 1
shot ui_shopping_items_editor_kb
adb shell uiautomator dump /sdcard/kb_items.xml >/dev/null 2>&1; adb pull /sdcard/kb_items.xml /tmp/kb_items.xml >/dev/null 2>&1
if grep -q 'text="حفظ"' /tmp/kb_items.xml 2>/dev/null; then echo "KB_SAVE_PROOF_shopping_items PASS"; else echo "KB_SAVE_PROOF_shopping_items FAIL"; fi
if grep -q 'text="إلغاء"' /tmp/kb_items.xml 2>/dev/null; then echo "CANCEL_TOP_PROOF_shopping_items PASS"; else echo "CANCEL_TOP_PROOF_shopping_items FAIL"; fi
tap_text "حفظ"; sleep 3
shot ui_shopping_items_after_save
adb pull "$DB" /tmp/post_items.db >/dev/null 2>&1
AFTER_I=$(python3 - /tmp/post_items.db <<'PY'
import sqlite3, sys
try:
    print(sqlite3.connect(sys.argv[1]).execute("select coalesce(max(id),0) from shopping_items").fetchone()[0])
except Exception:
    print("err")
PY
)
if [ -n "$AFTER_I" ] && [ "$AFTER_I" != "err" ] && [ "$AFTER_I" != "$BEFORE_I" ]; then
  echo "SCREEN_SAVE_PROOF_shopping_items PASS ($BEFORE_I → $AFTER_I)"
else
  echo "SCREEN_SAVE_PROOF_shopping_items FAIL ($BEFORE_I → $AFTER_I)"
fi

echo "== 5) فحص القاعدة بعد الترقية"
adb pull "$DB" db_after.db
python3 ci/db_check.py db_after.db check
python3 ci/db_check.py db_after.db recurring
# إثبات إن الحفظ من النافذة الجديدة وصل للقاعدة فعلًا (مش بس الشاشة اتقفلت).
CHECKUI=$(python3 -c "import sqlite3;print(sqlite3.connect('db_after.db').execute(\"select count(*) from tasks where title='CheckUI'\").fetchone()[0])" 2>/dev/null || echo 0)
if [ "${CHECKUI:-0}" -ge 1 ]; then echo "SAVE_PROOF PASS: المهمة CheckUI اتحفظت في القاعدة"; else echo "SAVE_PROOF FAIL: المهمة CheckUI مش في القاعدة"; fi
echo "تجاوزات مسار المستخدم في الرن: $OVERRIDES (كل واحدة مطبوعة فوق باسم الراوت)"
NOTE_ROW=$(python3 - db_after.db <<'PY'
import sqlite3, sys
try:
    c = sqlite3.connect(sys.argv[1])
    n = c.execute("select count(*) from notes where title like '%CheckNote%'").fetchone()[0]
    print(1 if n else 0)
except Exception:
    print(0)
PY
)
if [ "$NOTE_ROW" = "1" ]; then echo "NOTE_SAVE_PROOF PASS: الملاحظة CheckNote اتحفظت في القاعدة"; else echo "NOTE_SAVE_PROOF FAIL: الملاحظة CheckNote مش في القاعدة"; fi
