# الكلمات المفتاحية غير العاملة في Magnetar (magc v3.9)

> تم التحقق **تجريبياً**: توليد برنامج `.mg` مصغّر لكل كلمة + ترجمته بـ `magc` + تشغيله،
> مقارنةً مع مصدر المعجم `src/lexer/lexer.c` والمحلّل `src/parser/parser.c`
> والوثيقة `docs_mag/all_key_words.md`. الهدف `x86_64`. مجموعة المشروع `tests/run.sh` = **93/93**.
>
> المفتاح: **❌ لا تعمل إطلاقاً** · **⚠️ تعمل جزئياً**.
>
> **ملخّص:** من الـ**86** كلمة موثّقة، **85 تعمل** و**1 جزئية** و**0 لا تعمل**.
> الكلمات **التي لا تعمل إطلاقاً** (4): `double`, `interface`, `trait`, `module`.

---

## ❌ كلمات لا تعمل إطلاقاً

| الكلمة | الحالة | الدليل (تجريبي + مصدر) | ملاحظات |
|---|---|---|---|
| `double` | ❌ لا تعمل | `double d = 1.5;` → خطأ `type 'double' is not supported; use 'float' (32-bit IEEE)`. المعجم يحجزها `TOK_KW_DOUBLE` (`src/lexer/lexer.c:88`)، والمحلّل يرفضها صراحةً (`src/parser/parser.c:1157` `if (t == TOK_KW_DOUBLE) ... report_error`). أيضاً `let double = 1;` يفشل. | كلمة **محجوزة لكنها غير مدعومة**؛ غير مدرجة ضمن الـ86؛ لا يمكن استخدامها حتى كاسم متغيّر. استخدم `float` (32-بت IEEE). الوثيقة `docs_mag/02_basics.md` و`docs_mag/12_notes_and_limitations.md` تقول نفس الشيء. |
| `interface` | ❌ لا تعمل | `interface Drawable { fn draw() -> void; }` → أخطاء نحوية `Expected ';' after variable declaration`, `Expected '{' to start block`. **لا وجود لـ`interface` في جدول المعجم** (`check_keyword`, `src/lexer/lexer.c:83`). | **ليست كلمة مفتاحية في المترجم v3.9.** (`interface x;` داخل دالة قد "يصرف" عرضاً كنوع مجهول، لكن بناء `interface X {...}` لا يُحلَّل.) الوثيقة `docs_mag/06_structs_enums.md` تذكرها "معرّفة في النحو فقط" — **غير صحيح** لهذا الإصدار. |
| `trait` | ❌ لا تعمل | `trait Movable { fn mv() -> void; }` → أخطاء نحوية. **لا وجود لـ`trait` في المعجم.** | **ليست كلمة مفتاحية.** الوثيقة تقول "معرّفة في النحو فقط" — غير صحيح. البديل الوحيد `impl`. |
| `module` | ❌ لا تعمل | `module M { }` → `Expected ';' after variable declaration`. **لا وجود لـ`module` في المعجم.** | **ليست كلمة مفتاحية.** نظام الوحدات **نصّي** عبر `use`؛ **لا namespaces** (`docs_mag/12_notes_and_limitations.md`). |

---

## ⚠️ كلمات تعمل جزئياً (تُحلَّل لكن السلوك ناقص)

> هذه الكلمات **تعمل** في شكلها الأساسي، لكن فيها قيود مُتحقَّقة تجريبياً تجعلها غير مكتملة.

| الكلمة | الحالة | ما الذي يعمل | ما الذي لا يعمل / القيود |
|---|---|---|---|
| `export` | ⚠️ | يُحلَّل ويُصدر التعريف (`AST_EXPORT_DECL`). `export struct/class/enum` يعمل. | **تسجيل الرموز ناقص**: `semantic_check` (`src/semantic/semantic.c`) لا يفكّ `AST_EXPORT_DECL`. `export fn foo` + استدعاء `foo` → `undefined function 'foo'`. `export fn main` → تحذير `entry function 'main' was not defined` (يعمل رغمه). `export let g=5;` → `g` يُقرأ `0`. **`export` لا يعزل الوحدات** (التضمين نصّي)؛ الوثيقة `docs_mag/08_modules.md` تقول "لا `export` فعّال". |
| `copy` | ⚠️ | نسخ **عميق** على **مؤشرات كومة** (`new`/`alloc`). | **SIGSEGV (rc=139) على قيم مكدّس/بنى** (`P a={1,2}; copy a`). التنفيذ يقرأ حجم الكتلة من `ptr-8` ترويسة `mmap` (`src/backend/x86_64/codegen.c` ~`TOK_KW_COPY`, ~4718). **ARM64 بلا تنفيذ** (لا معالجة `TOK_KW_COPY` في `src/backend/arm64/codegen.c`؛ يُترجم لكن بلا نسخ). x86-64 فقط مُتحقَّق. |
| `clone` | ⚠️ | مرادف لـ`copy`. | نفس قيود `copy` (كومة فقط؛ يسقط على المكدّس؛ x86-64 فقط). |
| `nan` | ⚠️ | `print(nan)`→`nan`؛ الانتشار الحسابي (`nan+1=nan`,`nan*0=nan`). | **مقارنات IEEE NaN غير مُطبَّقة**: `nan==nan`→`1`, `nan!=nan`→`0`, `nan<x`→`1`, `nan>x`→`0`. الوثيقة لا تدّعي دلالات NaN للمقارنة. |
| `dword` | ⚠️ | نوع 32-بت؛ `sizeof=4`. | **طباعة القيم > INT32_MAX بإشارة موقعة**: `dword d=4000000000; print(d)`→`-294967296`. لا صيغة unsigned موثّقة. |
| `try` | ⚠️ | `try {...}`؛ مع `catch`/`finally`. | **`try` بلا `catch` يبتلع الاستثناء** (`try{throw 1;}`→يستمر، خروج 0). |
| `catch` | ⚠️ | `catch {}`, `catch e {}`, `catch (e) {}` **تُحلَّل**. | **المعرّف مهمل**: استخدام `e`→`undefined variable 'e'`. **لا قيمة استثناء**. |
| `finally` | ⚠️ | يُنفَّذ بعد `try/catch`. | في **مسار الرمي** قد لا يُنفَّذ (الوثيقة `12` تذكر ذلك لـARM64؛ و`try{throw}finally{}` بلا `catch` → الرمي مبتلع). |
| `throw` | ⚠️ | يُطلق؛ `throw;` مسموح. | **حمولة `throw v` تُهمل**. غير المُلتقَط **داخل `try`** يُبتلع؛ غير المُلتقَط **خارج `try`**→`Unhandled Exception!` + خروج 1. |
| `impl` | ⚠️ | `impl P { fn... }` يعمل (`Type_method`). | `impl Trait for Type {...}` **يُحلَّل لكن الدوال تُسمّى `Trait_*` لا `Type_*`**؛ `obj.method()`→`Undefined symbol 'Type_method'`. استدعاء `Trait_method(obj)` يعمل. |
| `extern` | ⚠️ | `extern fn sqrt(float)->float;` (stub معروف). `extern "c" fn ... from "libc.so.6"` + `--link`. `extern "c" fn ... as "sym"` / `from`. `extern fn ... as`. ربط `mag`. | **المخرجات المستقلة بلا libc**. `extern fn puts(...)` بلا ربط→**SIGSEGV**. `extern "c"` + `--link` **بلا `from`**→خطأ `requires from "library"`. `from "libc"`→`DT_NEEDED libc` (الصحيح `libc.so.6`). `extern "c"` يرفض float/any/struct مع `from`. |

---

## ملاحظات عامة

- **الكلمات الموثّقة الأخرى تعمل** (85 من 86؛ `export` الكلمة الوحيدة جزئية؛ و`copy`/`clone`/`nan`/`dword`/`try`-`catch`/`throw`/`impl`/`extern` لها قيود جزئية كما أعلاه).
- **كلمتان محجوزتان غير موثّقة**: `ptr` (`ptr<T>`, تعمل)، `double` (محجوزة ولا تعمل). **`entry` ليست كلمة معجم** بل "كلمة ميتة" تعمل (`entry fn name()`، `src/parser/parser.c:4265`).
- **`interface`, `trait`, `module`, `namespace`, `import`, `abstract`, `override`, `virtual`, `constexpr`, `typedef` وما شابه ليست كلمات مفتاحية** ولا تعمل.
- **لا يمكن استخدام أي كلمة مفتاحية (بما فيها `print`,`len`,`alloc`,`new`,`free`,`exit`,`sizeof`,`double`) كمعرّف** لمتغيّر/دالة/نوع.
- **قيود نحوية تكسر الترجمة رغم الكلمة الصحيحة**: `if`/`else`/الحلقات **تتطلّب `{}`**؛ `->` للإرجاع و`.` للحقول (`p->x` غير مدعوم)؛ `(*p).x` على بنى مؤشَّرة قد يفشل (SIGSEGV).
- الوثيقة `docs_mag/all_key_words.md` تدّعي أن **الـ86 كلها "تعمل ومُختبرة بالكامل"**؛ هذا **غير دقيق** تماماً: `export` جزئية، وفي `copy/clone/nan/dword/try-catch/throw/impl/extern` قيود جزئية مُوثّقة أعلاه، وثلاث كلمات مذكورة في الوثائق (`interface/trait/module`) غير موجودة، و`double` محجوزة لكنها مرفوضة.

---

*تم التوليد تجريبياً بـ `magc v3.9`. لم يُعدَّل أي ملف في المستودع.*
