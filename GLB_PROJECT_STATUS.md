# حالة مشروع مكتبة GLB و3D في Magnetar

آخر تحديث: 2026-12-07

## تحديث 2026-12-07

- رُفع حد فك الصورة المضمّنة من 2 MiB إلى 128 MiB؛ خامات الخريطة تصل إلى
  102 MiB، لذا كان الحد القديم يمنع ظهور عدد كبير من خامات المباني.
- رفع `scripts/run_glb_viewer.sh` الحد الافتراضي لتجهيز الخامات إلى 2048 بكسل
  مع إبقاء `GLB_TEXTURE_SIZE` قابلًا للضبط.
- أضيف `scripts/convert_fbx_to_glb.py` لاستيراد FBX وخاماته المجاورة عبر Blender
  وتصديره كـ GLB مضمّن الخامات، بما في ذلك `OvergrownMesh/Overgrownmodel.fbx`.
- لقطة `/tmp/glb_gpu_frame.ppm` التي فُحصت تُظهر المبنى والخامات، لكن المبنى
  صغير نسبيًا داخل إطار الأرضية. محاولة إنشاء لقطة جديدة في هذه الجلسة لم تنجح
  لأن واجهة GUI لم تبدأ حتى تحت Xvfb؛ كما أبلغ تجهيز الخامات أن الصورة 71
  مقطوعة، وتحتاج هذه الصورة إلى فحص منفصل.

## ملخص سريع

المرحلة الأولى مكتملة ومتحقَّق منها على ملف المبنى الكبير
`FanghHa_Building_Blende.glb` (943MB). المكتبة تقرأ ترويسة GLB وقطعتي JSON وBIN،
وتحلل المشاهد والعقد والمجسمات والـ accessors والمواد والصور، وتفك كل الـ primitives
(227) مع lazy decode اختياري، وتحسب world matrices وbounds، وتنظف الذاكرة دون تسريب
أو انهيار.

المرحلة الثانية تتضمن عارض software rasterizer في `examples/glb_viewer.mg` يعمل فوق
`lib/gui_all.mg`: إسقاط perspective وdepth buffer وback-face culling وكاميرا orbit،
وتسلسل transforms عبر `node.world_matrix`، وخامات base-color المدمجة أو المحضرة
خارجيًا، وclipping قرب الكاميرا.

## الملفات

- `lib/glb_types.mg`: هياكل البيانات وثوابت GLB.
- `lib/glb_json.mg`: طبقة JSON المساعدة (قراءة أرقام/متجهات/مصفوفات).
- `lib/glb.mg`: المحلل والـ loader الأساسي (تحميل، تحقق، فك، transforms، bounds).
- `glb_parser.mg`: واجهة `use "lib/glb.mg";`.
- `test_glb.mg`: برنامج اختبار المحلل (أعلام `--lazy --decode --bounds`).
- `tests/glb_phase1.sh`: اختبارات قبول/رفض قابلة لإعادة التشغيل.
- `examples/glb_viewer.mg`: عارض المرحلة الثانية.
- `test_glb_view.mg`: عارض اختباري يطبع ملخصًا وbound center وframe PPM.

## نتائج التحقق الحالية

```text
./magc test_glb.mg -o /tmp/magnetar_glb_debug
/tmp/magnetar_glb_debug --bounds

Counts: scenes=1 nodes=181 meshes=179 accessors=829 bufferViews=905
        materials=27 textures=81 images=76 samplers=1
Primitives: decoded=227 undecoded=0
First primitive: mesh=0 primitive=0 mode=4 pos_accessor=0 idx_accessor=3 decoded=yes
  vertex[0].position = (1.5955, 20.9562, 23.1164)
  index[0] = 52
compute_bounds(): ok
Bounds min=(-16.8015, -0.125, -61.9173)
Bounds max=(59.0916, 7.1541, 3.7543)
Freed OK
```

تم التحقق من صحة الـ bounds بإعادة حسابها في Python بنفس صيغة `from_trs`
(column-major، `m[col*4+row]`) فطابقت المكتبة تمامًا.

اختبارات المرحلة الأولى:

```text
PASS valid GLB
PASS bad magic
PASS bad version
PASS bad length
PASS truncated chunk
PASS invalid JSON
PASS accessor range
GLB phase-1 tests passed.
```

اختبار العارض على ملف المبنى:

```text
./magc examples/glb_viewer.mg -o /tmp/magnetar_glb_viewer
/tmp/magnetar_glb_viewer FanghHa_Building_Blende.glb --once

Loading GLB viewer scene: FanghHa_Building_Blende.glb
First frame triangles=13830
(exit 0)
```

## إصلاحات هذه الجلسة

1. `glb_json_root_raw`: كانت المقارنة تتم char-بـ-char على عنوانين خاطئين فتفشل
   دائمًا وتُرجع `nodes=0`. استُبدلت بـ `str_equals` على نتيجة
   `glb_json_copy_slice`. النتيجة: `nodes=181`.
2. حذف وسيط زائد من استدعاء `glb_decode_indices` (`primitive.vertex_count`).
3. فهرسة حقول المؤشر داخل struct (`accessor.min_values[i]`، `nil`) كانت تُترجم
   خطأ وتُرجع قيمًا تالفة. عولجت عبر متغير محلي أولًا في:
   `glb_parse_accessors` و`glb_compute_bounds` وتوليد indices و`node.children` و
   `scene.nodes`.
4. `glb_json_vec2/vec3/vec4`: كانت تستخدم مصفوفات stack تُمرَّر لدالة وتتلف.
   استُبدلت بـ `alloc<float>` على heap.
5. `glb_pow10`: خوارزمية exponentiation-by-squaring كانت تُترجم خطأ وتُرجع
   `e^popcount(e)`. استُبدلت بحلقة ضرب/قسمة بسيطة مع حد 320. أصلح قراءة الأرقام
   بصيغة scientific notation (مثل `1.0959459793673243e-13`).
6. ترتيب التحقق من الصور: كانت `glb_validate_buffer_accessors` تفحص الصور قبل
   تحليلها (`image_count=0`). نُقل الفحص إلى `glb_validate_images` ويُستدعى بعد
   `glb_parse_images`.
7. العارض: كانت `static string GLB_TEXTURE_ROOT = ""` تُستعمل مع `len()` فتسبب
   SIGSEGV. استُبدل الفحص بعلم `GLB_TEXTURE_ROOT_SET` من نوع `int`.
8. العارض: `static Image** GLB_TEXTURE_IMAGES = null` (مؤشر إلى نوع struct مستورد)
   يتجاهل المترجم تهيئته وإسناده، فيبقى غير null ويسبب انهيارًا عند التنظيف.
   غُيّر النوع إلى `char**` مع `cast<Image**>` عند الاستخدام، وأُضيف تصفير صريح
   للمتغيرات العامة في بداية `main`.
9. إضافة `tests/glb_phase1.sh` إلى هدف `make test`.
10. إصلاح مخزن العمق في العارضين: استخدام `float*` مباشر بدل تحويل مخزن `char*`
    أثناء القراءة والكتابة؛ بعد الإصلاح صار الإطار يكتب البكسلات بدل إسقاط كل
    المثلثات في اختبار العمق.
11. إضافة `gui_save_ppm()` إلى `lib/gui_all.mg` لحفظ لقطة framebuffer عند التشغيل
    عبر X11 الافتراضي أو framebuffer، واستدعاؤها من عارض GLB.
12. إصلاح مركز الكاميرا في `examples/glb_viewer.mg` ليستخدم bounds العالمية من
    `glb_compute_bounds()`، وإضافة إضاءة per-pixel بسيطة من normals بأسلوب قريب
    من raylib.
13. تخفيف العارض: lazy geometry loading، ميزانية LOD موزعة (`85000` مثلثًا
    كحد أقصى و`900` لكل primitive)، سماء/أفق/أرضية متدرجة، وكاميرا أعلى لعرض
    كامل footprint الخريطة بوضوح أكبر.
14. إضافة حركة داخل المشهد: WASD، Q/E، الأسهم، F لقلب اتجاه العرض، وR لإعادة
    ضبط الكاميرا، مع لوحة تحكم مرئية داخل النافذة.
15. تنظيف مخازن لوحة المفاتيح في `gui_shutdown()` وإزالة استدعاء الإنهاء
    المتسبب في crash من العارض؛ فحص GLB الأساسي عبر Valgrind انتهى بـ 0 bytes
    و0 blocks متبقية.

## عيوب Magnetar v3.9 المكتشفة عمليًا

- فهرسة حقل مؤشر داخل struct مباشرةً (`obj.ptr[i]`) غير موثوقة، خصوصًا `float*`.
  انسخ المؤشر إلى متغير محلي أولًا.
- مصفوفات stack تمرَّر لدالة (`float values[3]`) تتلف. استخدم `alloc<T>(n)`.
- exponentiation-by-squaring مع أساس float غير موثوقة. استخدم حلقة ضرب/قسمة بسيطة.
- المتغيرات العامة من نوع مؤشر إلى struct مستورد (`static Image**`) تتجاهل
  `= null` والإسناد لاحقًا. استخدم نوعًا أساسيًا (`char**`) مع `cast`.
- `len()` على `static string` غير مهيأة فعليًا (حتى مع `= ""`) يسبب SIGSEGV؛
  و`str_equals` معها يعطي نتيجة خاطئة. استخدم علم `int` بدل الاعتماد على القيمة
  الافتراضية.
- الوصول لحقول struct عبر مؤشر بالنقطة `p.field` لا `->`.
- `p + i*sizeof(T)` إزاحة بايتية؛ `p[i]` تراعي حجم العنصر.
- `1e30` literal غير مدعوم في الـ parser (`Expected ';' after variable declaration`).
- تحذيرات redefinition متعددة عند وجود أكثر من struct في ملف واحد — عيب في
  المترجم وليست أخطاء فعلية (الأنواع تبقى مستقلة).
- `gui_shutdown()` يسبب SIGSEGV بعد frame فيه عمليات float؛ العارض لا يستدعيه.
- الوصول المباشر للملف يستخدم syscalls لينكس (`sys_open/sys_read/sys_lseek/sys_close`)
  بسبب مشكلة في `lib/file.mg`، لذا هذا الجزء خاص بـ Linux/x86_64 حاليًا.

## حالة المراحل

### المرحلة الأولى — مكتملة

التحميل، تحليل metadata، التحقق من الحدود، فك POSITION/NORMAL/TEXCOORD وindices،
world matrices، bounds، lazy decode، والتنظيف بعد النجاح أو الفشل. لا يزال دعم بعض
امتدادات glTF وsparse accessors خارج النطاق.

### المرحلة الثانية — prototype قيد التطوير

منفّذ: perspective projection مع clipping قرب الكاميرا، depth buffer، back-face
culling، transforms عالمية، base-color textures، كاميرا orbit، triangle budget
قابل للضبط، وخيار `--once`.

المتبقي:
- دعم صور JPEG وURI الخارجية مباشرةً، واستعمال normal/metallic/roughness maps في
  software renderer.
- إزالة سقف المعالجة عبر batching/LOD تكيفي؛ العارض GPU موجود للمشاهد الثقيلة.
- إصلاح `gui_shutdown()` واعتماد دورة حياة نافذة نظيفة.

التحقق البصري الأخير عبر `test_glb_view.mg` على Xvfb: `16474` مثلثًا مفحوصًا،
`193813` بكسلًا مكتوبًا، واللقطة محفوظة في `/tmp/glb_view_frame.ppm` (ثم حُوّلت
إلى PNG للفحص). العارض الرئيسي يحمّل الملف ويعالج `977071` مثلثًا، ويكتب
`124254` بكسلًا في لقطة `/tmp/glb_viewer_frame.ppm` مع إضاءة normals. آخر لقطة
GPU جرى فحصها محفوظة في `/tmp/glb_gpu_frame.ppm`.

### المرحلة الثالثة — التصادم

لم تبدأ. الخطة: AABB لكل primitive/node، broad phase، narrow phase ray/triangle أو
capsule/triangle، جاذبية واحتكاك وfixed timestep.

### المرحلة الرابعة — حلقة اللعبة

لم تبدأ. الخطة: تحديث ثابت، إدخال مستقل عن renderer، كيان لاعب وكاميرا، وربط عقد
GLB بنقاط البداية والعناصر التفاعلية.

## نقطة الاستئناف

الخطوة التالية الأوضح: جعل العارض يستخدم `glb_compute_world_matrices()` و
`node.world_matrix` بدل `viewer_transform_position` المحلي، ثم إضافة textures و
clipping. قبل أي توسيع، أبقِ اختبارات الرجوع هذه خضراء:

```bash
./magc test_glb.mg -o /tmp/magnetar_glb_debug
/tmp/magnetar_glb_debug --bounds
bash tests/glb_phase1.sh
./magc examples/glb_viewer.mg -o /tmp/magnetar_glb_viewer
/tmp/magnetar_glb_viewer FanghHa_Building_Blende.glb --once
```
