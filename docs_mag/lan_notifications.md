# 🔔 الإشعارات عبر الشبكة المحلية — `lib/net_sink.mg`

**الوصف:** إرسال إشعارات Magnetar من لينيكس إلى هاتف أندرويد على نفس Wi-Fi عبر TCP + JSON.  
**الملفات:** `lib/net_sink.mg`, `lib/notification.mg`, `examples/lan_notify_demo.mg`, `android/LanNotify/`.

---

## 🧭 الفكرة

```text
مagnetar / لينيكس                         هاتف أندرويد
┌───────────────────────┐               ┌────────────────────────┐
│ notify_info/success/  │               │ RelayService Foreground│
│ notify_error(...)     │               │ Socket + AUTH + JSON   │
│          │            │               │ NotificationManager    │
│          ▼            │   TCP 8765    │ قنوات low/normal/critical│
│ lib/notification.mg   │ ────────────► │ شريط الإشعارات         │
│ lib/net_sink.mg       │   NDJSON      │ إعادة اتصال تلقائية   │
└───────────────────────┘               └────────────────────────┘
```

- البروتوكول: TCP، سطر واحد JSON لكل إشعار (NDJSON). لا WebSocket، لا TLS، لا اعتماديات خارجية.
- الجهة التي تستمع: لينيكس. الجهة التي تتصل: الهاتف.
- التوثيق: رمز مشترك `Shared Token`.

---

## 📦 البروتوكول

### 1) المصافحة

من الهاتف إلى لينيكس:

```text
AUTH <token>\n
```

من لينيكس إلى الهاتف:

```text
AUTH_OK\n
AUTH_ERR\n
```

### 2) الإشعار

سطر JSON واحد ينتهي بـ `\n`:

```json
{"id":"ntf-1","app":"Magnetar LAN","title":"Task finished","body":"Build completed on the Linux machine.","urgency":"normal","timestamp":1797625912}
```

| الحقل | النوع | المعنى |
|---|---|---|
| `id` | string | معرّف فريد؛ تحديث نفس الإشعار إذا تكرر |
| `app` | string | اسم التطبيق/المصدر |
| `title` | string | العنوان |
| `body` | string | النص |
| `urgency` | string | `low` أو `normal` أو `critical` |
| `timestamp` | int | ثوانٍ UNIX |

خريطة الأولوية في Magnetar:

| الدالة | `urgency` | قناة أندرويد |
|---|---|---|
| `notify_info()` | `low` | `lan_low` |
| `notify_success()` | `normal` | `lan_normal` |
| `notify_warning()` | `normal` | `lan_normal` |
| `notify_error()` | `critical` | `lan_critical` |
| `notify_alarm()` | `critical` | `lan_critical` |

---

## 🐧 التشغيل على لينيكس

### 1) توليد رمز قوي

```bash
export TOKEN=$(openssl rand -hex 32)
printf '%s\n' "$TOKEN"
```

احتفظ بهذا الرمز؛ ستُدخله في تطبيق الهاتف. يجب ألا يحتوي على مسافات.

### 2) معرفة IP لينيكس على نفس الشبكة

```bash
ip addr show
```

افترض أنه `192.168.1.12`. في تطبيق الهاتف تُدخل **IP لينيكس**، وليس IP الهاتف.  
عنوان الهاتف في هذه التجربة: `192.168.1.18`.

### 3) السماح بالمنفذ في الجدار الناري

```bash
sudo ufw allow from 192.168.1.18 to any port 8765 proto tcp
```

أو مع firewalld:

```bash
sudo firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address="192.168.1.18" port port="8765" protocol="tcp" accept'
sudo firewall-cmd --reload
```

إذا كان الراوتر يفعّل `AP Isolation`/`Client Isolation`، عطّله؛ وإلا لن يرى الهاتف لينيكس.

### 4) بناء وتشغيل المثال

```bash
cd /home/oussama/Desktop/OUSSAMA/magnetar
./magc examples/lan_notify_demo.mg -o /tmp/lan_notify_demo
/tmp/lan_notify_demo "$TOKEN" 8765
```

تظهر تحذيرات `redefinition of function ...` بسبب تكرار تعريفات `extern` بين الوحدات؛ البناء ينجح رغمها.

المثال:
- يفتح `0.0.0.0:8765` ولا يحجب البرنامج.
- يطبع `LAN notification sink listening ...`.
- يرسل إشعاراً تجريبياً كل 3 ثوانٍ بعد اتصال عميل واحد على الأقل.

لإيقافه: `Ctrl+C`.

---

## 🤖 تطبيق أندرويد

المشروع: `/home/oussama/Desktop/OUSSAMA/magnetar/android/LanNotify/`.

### البناء والتثبيت

الطريقة الأسهل: افتح المجلد `android/LanNotify/` في Android Studio، ثم **Sync** و**Run** على الهاتف المتصل.

اختياري من سطر الأوامر إن كان Gradle و SDK متاحين:

```bash
cd /home/oussama/Desktop/OUSSAMA/magnetar/android/LanNotify
gradle wrapper --gradle-version 8.7
./gradlew assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

التحقق من الاتصال بالكابل:

```bash
adb devices
# R8YY60QKBGB device
```

### الإعدادات داخل التطبيق

1. امنح صلاحية `POST_NOTIFICATIONS` عند الطلب (Android 13+).
2. `عنوان IP لحاسوب لينيكس`: مثلاً `192.168.1.12` (ليس `192.168.1.18`).
3. `المنفذ`: `8765`.
4. `رمز التحقق`: نفس قيمة `$TOKEN`.
5. اضغط **اتصال**؛ يجب أن تظهر `Connected · 192.168.1.12:8765`.
6. زر **إشعار تجريبي** يتحقق من قنوات الإشعارات محلياً.
7. بعد تشغيل مثال لينيكس تبدأ الإشعارات بالوصول تلقائياً.

الخدمة تعمل كـ Foreground Service بإشعار حالة هادئ وتزر **قطع اتصال**. تعيد المحاولة تلقائياً بتأخير `1s → 2s → 4s → ... → 30s` عند انقطاع الشبكة أو رفض التوكن.

---

## 🧪 اختبار سريع بدون أندرويد

عميل Python محاكٍ للهاتف:

```bash
python3 - <<PY
import socket
token = "$TOKEN"
s = socket.create_connection(("127.0.0.1", 8765), 2)
s.sendall(("AUTH " + token + "\n").encode())
print(s.recv(64).decode().strip())
s.settimeout(8)
print(s.recv(4096).decode().strip())
PY
```

المتوقع:

```text
AUTH_OK
{"app": "...", "body": "...", "id": "...", "timestamp": ..., "title": "...", "urgency": "normal"}
```

إذا ظهر `AUTH_ERR` فالرمز مختلف عن رمز الخادم.

---

## 🧩 الاستخدام داخل تطبيق Magnetar موجود

```magnetar
use "notification.mg";
use "string.mg";

extern fn sleep_ms(int ms) -> void;

fn main(int argc, char** argv) -> int {
    string token = "change-this-secret";
    notify_init(860, 520);
    notify_set_app_name("My App");

    if (!notify_lan_enable(8765, token)) { return 1; }

    while (true) {
        notify_update(100);        // تستدعي net_sink_poll() داخلياً
        notify_success("Saved", "File written to disk.");
        sleep_ms(100);
    }
    notify_shutdown();
    return 0;
}
```

إن كان البرنامج لا يستدعي `notify_update()`، استدعِ `notify_lan_poll()` يدوياً في الحلقة.

API المتاحة:

```magnetar
fn notify_lan_enable(int port, string token) -> bool;
fn notify_lan_disable() -> void;
fn notify_lan_poll() -> void;
fn notify_lan_clients() -> int;
```

واجهة أدنى مستوى في `net_sink.mg`:

```magnetar
fn net_sink_init(int port, string token) -> bool;
fn net_sink_poll() -> void;
fn net_sink_publish(string id, string app, string title, string body, string urgency, int timestamp) -> int;
fn net_sink_client_count() -> int;
fn net_sink_port() -> int;
fn net_sink_stats(int* accepted, int* rejected, int* dropped) -> void;
fn net_sink_shutdown() -> void;
```

---

## 🛠️ استكشاف الأخطاء

| العرض | السبب المحتمل | الحل |
|---|---|---|
| `Failed to bind TCP port` | المنفذ `8765` مستخدم | غيّر المنفذ في الطرفين أو أوقف العملية المنافسة |
| `Token rejected by Linux host` | الرمز غير مطابق | انسخ الرمز من لينيكس إلى الهاتف بدون مسافات |
| اتصال ثم `No data · reconnecting` | لا توجد إشعارات أو انقطاع Wi-Fi | تأكد أن مثال لينيكس يرسل وأن الهاتف على نفس الشبكة |
| الإشعار لا يظهر | صلاحية الإشعارات مرفوضة | اسمح بـ Notifications للتطبيق |
| لا يرى الهاتف لينيكس | جدار ناري أو AP Isolation | افتح TCP/8765 وعطّل عزل العملاء |
| `AUTH_OK` لكن لا JSON | لا يوجد عميل/حدث بعد | أرسل إشعاراً من لينيكس أو انتظر 3 ثوانٍ في المثال |

---

## 📝 ملاحظات تطوير داخلية

- `net_sink.mg` لا يستورد `lib/net.mg` لتقليل تحذيرات redefinition للـ `extern`.
- `sys_send` في backend يتجاهل وسيط flags، لذا `MSG_NOSIGNAL` غير فعلي؛ بدلاً منه يتم تجاهل `SIGPIPE` عبر `sys_rt_sigaction`.
- مصفوفة `pollfd` تُبنى بمؤشر متحرك `char* pc` وليس بحساب إزاحة ثابت داخل الحلقة؛ تفادياً لخلل في المترجم كان يجعل المراقب الأول يُكتب فوقه.
- الحد الأقصى: 8 عملاء متصلين في آن واحد.
- البروتوكول غير مشفر؛ استخدمه فقط داخل شبكة موثوقة أو خلف VPN.
