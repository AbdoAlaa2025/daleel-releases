#!/usr/bin/env bash
# تثبيت APK على المحاكي، فتحه، تمشية الشاشات، وتصوير كل شاشة.
# المتغيرات: PKG (اسم الباكدج) · ACT (النشاط، اختياري) · WALK (خطوات مفصولة بـ ;)
#            ROTATION (0 = portrait، 1 = landscape — افتراضي 0)
#
# شكل الخطوات في WALK:
#   xy:X,Y         دوسة بإحداثيات الشاشة. دي الطريقة الأساسية، وبتشتغل مع
#                  شاشات Compose اللي مابتسيبش نص ظاهر في uiautomator.
#                  مثال: xy:160,455
#   tap:النص       دوسة على عنصر بالنص أو الوصف أو الـid. بتدوّر على text
#                  و content-desc و resource-id، وبتاخد أول عنصر مطابق.
#                  مثال: tap:التالي
#   أي حاجة تانية   بتتنفذ كأمر adb shell خام.
#                  مثال: pm grant com.example.app android.permission.POST_NOTIFICATIONS
#
# بعد كل خطوة بنستنى الشاشة تهدى (بحد أقصى 20 ثانية) وبعدين بنصور.
set -u

# كل نداء adb ليه مهلة: uiautomator/screencap بيعملوا hang على الإيميوليتر
# (ده اللي كان بيخلّي الجولة تعلّق لحد ما الـjob يتلغي بعد ١٥ دقيقة).
adbq() { timeout 25 adb "$@" < /dev/null; }

shot() {
  adbq shell screencap -p "/sdcard/$1.png" < /dev/null >/dev/null 2>&1
  adbq pull "/sdcard/$1.png" "$1.png" < /dev/null >/dev/null 2>&1
  echo "shot $1"
}

dump_ui() {
  adbq shell uiautomator dump /sdcard/ui.xml < /dev/null >/dev/null 2>&1
  adbq pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1
}

# استنى لحد ما الشاشة تهدى: مرتين ورا بعض نفس الـdump، بحد أقصى 20 ثانية.
wait_idle() {
  local prev="" cur="" t=0
  sleep 1
  while [ "$t" -lt 20 ]; do
    dump_ui
    cur=$(md5sum /tmp/ui.xml 2>/dev/null | awk '{print $1}')
    if [ -n "$cur" ] && [ "$cur" = "$prev" ]; then return 0; fi
    prev="$cur"
    sleep 2
    t=$((t + 2))
  done
  return 0
}

# بيدوّر على أول عنصر فيه النص المطلوب في text أو content-desc أو resource-id
# ويطبع "x y" وسط العنصر.
cat > /tmp/find_text.py <<'PY'
import re, sys, io
want = sys.argv[1]
try:
    s = io.open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
except Exception:
    sys.exit(0)
# كل عنصر <node ...> — بنقرا خصائصه ونشوف bounds
# الأولوية للنص الظاهر: العنصر اللي عليه النص هو اللي بيتداس، مش حاوية قبلها
# (كان بياخد content-desc بتاع الأيقونة المصغّرة ويدوس في نص الشاشة)
for attr in ('text', 'content-desc', 'resource-id'):
    for node in re.finditer(r'<node\b[^>]*>', s):
        tag = node.group(0)
        if not want:
            continue
        m = re.search(attr + r'="([^"]*)"', tag)
        if not m or want not in m.group(1):
            continue
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
        if not b:
            continue
        print((int(b.group(1)) + int(b.group(3))) // 2, (int(b.group(2)) + int(b.group(4))) // 2)
        raise SystemExit(0)
PY

# بيسحب جوه أول عنصر قابل للتمرير على الشاشة (ولا في نص الشاشة لو ملقاش)
scroll_step() {
  dump_ui
  local b
  b=$(python3 - <<'PY'
import re, io
try:
    s = io.open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
except Exception:
    raise SystemExit(0)
for node in re.finditer(r'<node\b[^>]*>', s):
    tag = node.group(0)
    if 'scrollable="true"' not in tag:
        continue
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not b:
        continue
    x1, y1, x2, y2 = map(int, b.groups())
    cx = (x1 + x2) // 2
    print(cx, y2 - 40, cx, y1 + 40)
    break
PY
)
  if [ -n "$b" ]; then
    adbq shell input swipe $b 300 < /dev/null
    echo "scroll $b"
  else
    adbq shell input swipe 160 500 160 200 300 < /dev/null
    echo "scroll (fallback)"
  fi
}

# مطابقة النص بالظبط (مش substring) — «صدّر» في النافذة مش «صدّر نسخة احتياطية» في الصفحة
tap_exact() {
  dump_ui
  local coords
  coords=$(python3 - "$1" <<'PY2'
import re, sys, io
want = sys.argv[1]
try:
    s = io.open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
except Exception:
    sys.exit(0)
for node in re.finditer(r'<node\b[^>]*>', s):
    tag = node.group(0)
    hit = False
    for attr in ('text', 'content-desc'):
        m = re.search(attr + r'="([^"]*)"', tag)
        if m and m.group(1).strip() == want:
            hit = True
            break
    if not hit:
        continue
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not b:
        continue
    print((int(b.group(1)) + int(b.group(3))) // 2, (int(b.group(2)) + int(b.group(4))) // 2)
    break
PY2
)
  if [ -n "$coords" ]; then
    adbq shell input tap $coords < /dev/null
    echo "tapeq '$1' at $coords"
  else
    echo "NOT FOUND (exact): $1"
  fi
}

tap_text() {
  dump_ui
  local coords
  coords=$(python3 /tmp/find_text.py "$1" 2>/dev/null)
  if [ -n "$coords" ]; then
    adbq shell input tap $coords < /dev/null
    echo "tap '$1' at $coords"
  else
    echo "NOT FOUND: $1"
  fi
}

# اتجاه الشاشة لازم يبقى ثابت قبل اللانش. لو الشاشة لفت بعد ما التطبيق فتح،
# الأكتيفيتي بتتعاد وبيبان كأن التطبيق مات (شائع في الألعاب: onDestroy + SIGKILL).
ROT="${ROTATION:-0}"
for _ in $(seq 1 30); do
  b=$(adbq shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
  [ "$b" = "1" ] && break
  sleep 2
done
# دقة الشاشة الكاملة عشان اللقطات تتقري (320×640 كانت صغيرة أوي)
adbq shell wm size 1080x1920 < /dev/null >/dev/null 2>&1
adbq shell wm density 420 < /dev/null >/dev/null 2>&1

adbq shell settings put system accelerometer_rotation 0 < /dev/null >/dev/null 2>&1
adbq shell settings put system user_rotation "$ROT" < /dev/null >/dev/null 2>&1

# الأمر بيتنفذ فورًا بس اللف نفسه بياخد وقت. لو التطبيق فتح والشاشة لسه
# بالاتجاه القديم، الأكتيفيتي بتتعاد وبيبان كأن التطبيق مات. فبنتأكد إن اللف
# اتطبق فعلًا قبل اللانش: ROTATION_90 لـlandscape، ROTATION_0 لـportrait.
want="ROTATION_0"
[ "$ROT" = "1" ] && want="ROTATION_90"
got=""
for _ in 1 2 3; do
  got=$(adbq shell dumpsys display 2>/dev/null | grep -m1 -o 'ROTATION_[0-9]*' | head -1 | tr -d '\r')
  [ "$got" = "$want" ] && break
  sleep 1
done
if [ "$got" = "$want" ]; then
  echo "rotation: $ROT ($got) ✔"
else
  echo "ROTATION FAILED: مطلوب $want وطلع ${got:-<فاضي>} — اللانش هيكمل بالاتجاه الغلط"
fi

# استنى لحد ما التطبيق يرسم فعلًا: أول dump فيه عنصر تابع للباكدج، بحد أقصى 20 ثانية.
wait_drawn() {
  local t=0
  while [ "$t" -lt 20 ]; do
    dump_ui
    if grep -q "package=\"$PKG\"" /tmp/ui.xml 2>/dev/null; then echo "drawn after ${t}s"; return 0; fi
    sleep 2
    t=$((t + 2))
  done
  echo "NOT DRAWN within 20s"
  return 0
}

# صلاحيات root (صورة google_apis بتقبلها) — محتاجينها نقرا ملف النسخة الاحتياطية من جوه التطبيق
adbq root < /dev/null >/dev/null 2>&1
sleep 3
adbq wait-for-device < /dev/null >/dev/null 2>&1
echo "whoami: $(adbq shell id 2>/dev/null | tr -d '\r')"
# LOCALE: لو المطلوب نختبر على جهاز بلغة معيّنة (مثلاً ar-EG)، بنغيّر لغة النظام
# ونعيد تشغيل الـzygote (أسرع من reboot كامل) وبعدين نستنى النظام يرجع.
if [ -n "${LOCALE:-}" ]; then
  echo "== locale: $LOCALE"
  adbq shell settings put system system_locales "$LOCALE" < /dev/null >/dev/null 2>&1
  adbq shell setprop persist.sys.locale "$LOCALE" < /dev/null >/dev/null 2>&1
  adbq shell setprop persist.sys.language "${LOCALE%%-*}" < /dev/null >/dev/null 2>&1
  adbq shell setprop persist.sys.country "${LOCALE##*-}" < /dev/null >/dev/null 2>&1
  adbq shell setprop ctl.restart zygote < /dev/null >/dev/null 2>&1
  sleep 5
  adbq wait-for-device < /dev/null >/dev/null 2>&1
  for _ in $(seq 1 30); do
    b2=$(adbq shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
    [ "$b2" = "1" ] && break
    sleep 2
  done
  echo "locale now: $(adbq shell getprop persist.sys.locale 2>/dev/null | tr -d '\r')"
fi


if [ -f app-prev.apk ]; then
  echo "== upgrade test: install the older build first"
  adbq install -r app-prev.apk || { echo "PREV INSTALL FAILED"; exit 1; }
  echo "before: $(adbq shell dumpsys package "$PKG" | grep -m1 versionName | tr -d '\r')"
  adbq install -r app.apk || { echo "UPGRADE INSTALL FAILED — النسخة الجديدة مش بتتثبت فوق القديمة"; exit 1; }
  echo "after: $(adbq shell dumpsys package "$PKG" | grep -m1 versionName | tr -d '\r')"
  echo "UPGRADE OK"
else
  adbq install -r app.apk || { echo "INSTALL FAILED"; exit 1; }
fi

A="${ACT:-}"
if [ -z "$A" ]; then
  A=$(adbq shell cmd package resolve-activity --brief "$PKG" | tail -1 | tr -d '\r')
fi
echo "activity: $A"
adbq shell am start -W -n "$A"
wait_drawn
wait_idle
# أول لقطة بعد ما الشاشة ترسم وتستقر، مش في أول ثانية (الصورة الفاضية كانت لقطة بدري)
sleep 2
shot 00-launch

i=1
# خطوات مش بصرية (أوامر adb زي منح إذن) مش بتغيّر الشاشة، فلقطتها بتطلع نسخة من اللي قبلها.
# بنسجّل أسماء لقطاتها عشان حارس «لقطتين متطابقتين» مايفشلش على خطوة مامشيتش أصلًا.
: > skip-shots.txt
echo "${WALK:-}" | tr ';' '\n' | while read -r step; do
  step=$(echo "$step" | sed 's/^ *//; s/ *$//')
  [ -z "$step" ] && continue
  VIS=1
  NOW=0
  case "$step" in
    # now:<أمر> = نفّذ الأمر وصوّر على طول من غير ما تستنى الشاشة تهدى.
    # محتاجينه لشاشة الدخول اللي بتقعد أقل من ثانية قبل ما تختفي.
    now:*)
      adb shell "${step#now:}" < /dev/null
      NOW=1; VIS=0
      echo "now ${step#now:}"
      ;;
    # pull:<مسار على الجهاز> = اسحب ملف للـworkspace عشان يطلع في الـartifact.
    # screencap على الجهاز أسرع بكتير من exec-out، فبنستخدمه لشاشة بتختفي بسرعة.
    pull:*)
      adb pull "${step#pull:}" . < /dev/null >/dev/null 2>&1 || true
      echo "pulled ${step#pull:}"
      VIS=0
      ;;
    sh64:*) VIS=0 ;;
    xy:*)
      c="${step#xy:}"
      adbq shell input tap "${c%,*}" "${c#*,}" < /dev/null
      echo "tap xy $c"
      ;;
    sh64:*)
      # سكربت shell كامل للجهاز، متشفّر base64 عشان المسافات والاقتباس ما يتكسروش.
      # مهم: adbq بتحوّل stdin لـ/dev/null، فالأنبوب القديم (base64 -d | adbq shell sh)
      # كان بيوصل فاضي والأمر ما كانش بيتنفّذ خالص. الحل: نفكّ التشفير هنا ونبعت النص
      # كوسيط واحد لـsh -c على الجهاز.
      # adb بيوصل الوسايط كلمة واحدة ملزوقة، فـ"sh -c $SCRIPT" كان بيدّي sh -c الأمر الأول بس.
      # الحل الآمن: نكتب السكربت في ملف ونرفعه ونشغّله — مفيش اقتباس يتكسر.
      SCRIPT=$(printf '%s' "${step#sh64:}" | base64 -d)
      printf '%s' "$SCRIPT" > /tmp/step.sh
      adbq push /tmp/step.sh /data/local/tmp/step.sh < /dev/null >/dev/null 2>&1
      adbq shell sh /data/local/tmp/step.sh < /dev/null
      echo "sh64 ran"
      ;;
    # waitnotif:<باكدج> = يستطلع dumpsys notification لحد ما إشعار التطبيق يظهر،
    # وبعدين يفتح شريط الإشعارات ويصوّر. الاستطلاع بدل التخمين: لو مجاش خالص بيقول كده.
    waitnotif:*)
      want="${step#waitnotif:}"
      found=""
      # dumpsys notification بيذكر التطبيق حتى من غير إشعار نازل، فبنستطلع الشريط نفسه
      # ونشوف نص الإشعار في الـUI: ده الدليل الحقيقي إن الإشعار نزل.
      for k in $(seq 1 30); do
        adbq shell cmd statusbar expand-notifications < /dev/null >/dev/null 2>&1
        sleep 3
        dump_ui
        if grep -q "$want" /tmp/ui.xml 2>/dev/null; then
          found=1; echo "الإشعار ظهر في الشريط (محاولة $k)"; break
        fi
        adbq shell cmd statusbar collapse < /dev/null >/dev/null 2>&1
        sleep 10
      done
      [ -z "$found" ] && echo "NO NOTIFICATION for $want بعد 30 محاولة"
      echo "device time: $(adbq shell date 2>/dev/null | tr -d '\r')"
      adbq shell cmd statusbar expand-notifications < /dev/null >/dev/null 2>&1
      ;;
    # scrollto:<نص> = ينزل بالشاشة لحد ما النص يظهر، وبعدين يدوس عليه.
    # عشان شبكة «المزيد» طويلة والفلينج بيعدّي بلاطات كاملة.
    scrollto:*)
      want="${step#scrollto:}"
      hit=""
      for k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        dump_ui
        hit=$(python3 /tmp/find_text.py "$want" 2>/dev/null)
        if [ -n "$hit" ]; then adbq shell input tap $hit < /dev/null; echo "scrollto '$want' at $hit (خطوة $k)"; break; fi
        scroll_step > /dev/null
        sleep 1
      done
      [ -z "$hit" ] && echo "NOT FOUND (scrollto): $want"
      ;;
    tapeq:*) tap_exact "${step#tapeq:}" ;;
    tap:*) tap_text "${step#tap:}" ;;
    scroll*) scroll_step ;;
    screen:*)
      # الانتقال لشاشة معيّنة لازم يبدأ من بارد: --es screen على أكتيفيتي شغالة
      # مابتنقّلش، والشاشة بتفضل زي ما هي — وده بيدّي لقطات بتكدب.
      adbq shell am force-stop "$PKG" < /dev/null >/dev/null 2>&1
      sleep 1
      adbq shell am start -n "$PKG/.MainActivity" --es screen "${step#screen:}" < /dev/null >/dev/null 2>&1
      echo "screen ${step#screen:} (cold)"
      ;;
    am\ start*)
      # نفس القاعدة لو الخطوة أمر am start خام
      adbq shell am force-stop "$PKG" < /dev/null >/dev/null 2>&1
      sleep 1
      adbq shell $step < /dev/null
      echo "am start (cold)"
      ;;
    *) VIS=0; adbq shell $step < /dev/null ;;
  esac
  if [ "$NOW" = 1 ]; then
    shot "$(printf '%02d' "$i")-step"
  else
    wait_idle
    shot "$(printf '%02d' "$i")-step"
  fi
  [ "$VIS" = 0 ] && echo "$(printf '%02d' "$i")-step.png" >> skip-shots.txt
  i=$((i + 1))
done

# حارس اللقطات المكررة: لقطتين متطابقتين بالبكسل معناها الشاشة مامشيتش.
# لقطة مكررة مش لقطة ناقصة — هي لقطة بتكدب، والرن بيفشل.
SHOTS=""
for f in [0-9][0-9]-*.png; do
  [ -e "$f" ] || continue
  # 00-launch هي صورة الإقلاع نفسها: خطوة screen:<نفس الشاشة> بتطلع زيها بالظبط وده مش فشل.
  [ "$f" = "00-launch.png" ] && continue
  grep -qxF "$f" skip-shots.txt 2>/dev/null && continue
  SHOTS="$SHOTS $f"
done
DUPS=$(sha256sum $SHOTS 2>/dev/null | awk '{print $1}' | sort | uniq -d)
if [ -n "$DUPS" ]; then
  echo "== duplicate screenshots (identical pixels)"
  for d in $DUPS; do
    echo "  $(sha256sum $SHOTS | grep "^$d" | sed 's/^[0-9a-f]* *//' | tr '\n' ' ')"
  done
  echo "RESULT: FAIL — فيه لقطات متطابقة بالبكسل (خطوة مامشيتش)"
  exit 1
fi

echo "== ui hierarchy"
adbq shell uiautomator dump /sdcard/ui.xml < /dev/null >/dev/null 2>&1
adbq pull /sdcard/ui.xml ui.xml >/dev/null 2>&1 || adbq shell cat /sdcard/ui.xml > ui.xml 2>/dev/null
wc -c ui.xml 2>/dev/null || echo "no ui.xml"

echo "== ui hierarchy"
adbq shell uiautomator dump /sdcard/ui.xml < /dev/null >/dev/null 2>&1
adbq pull /sdcard/ui.xml ui.xml >/dev/null 2>&1 || adbq shell cat /sdcard/ui.xml > ui.xml 2>/dev/null
wc -c ui.xml 2>/dev/null || echo "no ui.xml"

MISMATCH=""
if [ -n "${EXPECT:-}" ]; then
  if grep -qF "$EXPECT" ui.xml 2>/dev/null; then
    echo "SCREEN OK: ظهر \"$EXPECT\""
  else
    MISMATCH=1
    echo "SCREEN MISMATCH: المفروض يظهر \"$EXPECT\" — الشاشة اللي وصلها:"
    grep -o 'text="[^"]*"' ui.xml 2>/dev/null | sed 's/text="//; s/"$//' | grep -v '^$' | head -25
  fi
fi

echo "== focus"
adbq shell dumpsys window | grep -E "mCurrentFocus" | head -3
echo "== crash buffer"
adbq logcat -d -b crash | tail -80 | tee crash.txt
adbq logcat -d > logcat.txt
echo "== process"
adbq shell ps -A | grep "$PKG" || echo "PROCESS NOT RUNNING"

# فحص أخطاء تحميل الكلاسات — أي VerifyError/NoClassDefFoundError/ClassNotFoundException يفشل الرن فورًا
# مقيّد بتطبيقنا: أخطاء كلاسات النظام (Settings/SliceDataConverter) ضوضاء ومش بتخصنا
CLASSERR=$( { grep -E 'VerifyError|NoClassDefFoundError' logcat.txt 2>/dev/null; grep -E "$PKG" logcat.txt 2>/dev/null | grep -E 'ClassNotFoundException|NoClassDefFoundError|VerifyError'; } | head -5 )
if [ -n "$CLASSERR" ]; then
  echo "== class load errors"
  printf '%s\n' "$CLASSERR"
  echo "RESULT: FAIL — خطأ تحميل كلاس (VerifyError/NoClassDefFound/ClassNotFound)"
  exit 1
fi

if [ -n "$MISMATCH" ]; then echo "RESULT: FAIL — المشي وقع على شاشة غير المتوقعة"; exit 1; fi
