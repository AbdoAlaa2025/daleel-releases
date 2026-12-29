#!/usr/bin/env bash
# اختبار ترقية: قديمة → ٥ مهام → الجديدة فوقها. يطبع أرقام إصدار القاعدة قبل وبعد.
set -u

PKG="${PKG:-com.aladdinadv.aicommunity}"
DBN="${DBN:-aic_default.db}"
DB="/data/data/$PKG/databases/$DBN"

adb root >/dev/null 2>&1 || true
sleep 4
adb wait-for-device
adb shell settings put global window_animation_scale 0 || true

echo "== 1) تثبيت القديمة"
adb install -r old.apk
adb shell am start -n "$PKG/.MainActivity" >/dev/null
sleep 15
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
sleep 18
adb shell screencap -p /sdcard/up1.png && adb pull /sdcard/up1.png after_upgrade_launch.png
adb shell am start -n "$PKG/.MainActivity" --es screen tasks >/dev/null
sleep 6
adb shell screencap -p /sdcard/up2.png && adb pull /sdcard/up2.png after_upgrade_tasks.png
adb shell am force-stop "$PKG"
sleep 2

echo "== 5) فحص القاعدة بعد الترقية"
adb pull "$DB" db_after.db
python3 ci/db_check.py db_after.db check
