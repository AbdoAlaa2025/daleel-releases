# tools

- **`publish_apk.sh` — غير مستخدم.** مفيش أي workflow ولا سكربت في الريبو بيناديه (اتأكد ٢٣ ديسمبر ٢٠٢٦).
  دَلِيل بينشر من `publish_apk_daleel.sh` → Cloudflare Pages، ومفيش GitHub releases.
  الملف لسه فيه `--notes "release $TAG"` اللي بيكتب وصف إصدار فاضي، فمتحاولش تنشر بيه زي ما هو.
  لو رجع للاستخدام: بوابة `tools/notes_gate.py` من `AbdoAlaa2025/release-registry` + `--notes-file`
  بوصف عربي حقيقي، و`gh release edit --notes-file` لو الإصدار موجود.
