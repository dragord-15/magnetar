# Magnetar LAN Notify — تطبيق أندرويد

استقبال إشعارات Magnetar من لينيكس على نفس شبكة Wi-Fi عبر TCP `8765` وNDJSON.

## التشغيل

1. افتح هذا المجلد في Android Studio، ثم **Sync** و**Run** على الهاتف المتصل بـ USB.
2. اسمح بصلاحية Notifications.
3. أدخل:
   - IP حاسوب لينيكس (مثلاً `192.168.1.12`، وليس IP الهاتف `192.168.1.18`).
   - المنفذ `8765`.
   - نفس الرمز المستخدم في لينيكس.
4. اضغط **اتصال**. زر **إشعار تجريبي** يتحقق من قنوات الإشعارات محلياً.

على لينيكس:

```bash
cd ../../..
./magc examples/lan_notify_demo.mg -o /tmp/lan_notify_demo
/tmp/lan_notify_demo "<shared-token>" 8765
```

## هيكل الكود

- `MainActivity.kt`: الإعدادات والحفظ في `SharedPreferences` وصلاحية الإشعارات.
- `RelayService.kt`: Foreground Service، قنوات `low/normal/critical`، وإشعار الحالة.
- `RelayThread.kt`: عميل Socket،握手 `AUTH <token>`، قراءة JSON سطراً بسطر، وإعادة اتصال exponential backoff.
- `NotificationPacket.kt`: تحليل JSON وعرضه كإشعار أندرويد.
- `Prefs.kt`: حفظ IP/Port/Token محلياً.

لا يعتمد التطبيق على AndroidX أو OkHttp أو Gson أو Coroutines.

الشرح الكامل والبروتوكول وخطوات الاختبار: `docs_mag/lan_notifications.md` في جذر المشروع.
