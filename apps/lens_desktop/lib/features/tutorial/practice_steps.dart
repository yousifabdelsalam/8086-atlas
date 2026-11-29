import 'package:flutter/services.dart';

const practiceExample = 'lecture06_addressing.asm';

enum PracticeCheck { movementBeat, motionOff, callBreakpoint }

final class PracticeStep {
  const PracticeStep(this.section, this.instruction, this.actions, {this.target, this.check});

  final String section;
  final String instruction;
  final List<Object> actions;
  final String? target;
  final PracticeCheck? check;
}

PracticeStep _press(String section, String instruction, String control, {String? highlight, PracticeCheck? check}) =>
    PracticeStep(section, instruction, [control], target: highlight ?? control, check: check);

PracticeStep _key(
  String section,
  String instruction,
  LogicalKeyboardKey key, {
  bool ctrl = false,
  bool shift = false,
  String? highlight,
  LogicalKeyboardKey? alternative,
  PracticeCheck? check,
}) => PracticeStep(
  section,
  instruction,
  [(key, ctrl, shift), if (alternative != null) (alternative, ctrl, shift)],
  target: highlight,
  check: check,
);

const _source = 'مثال المحاضرة';
const _step = 'التنفيذ خطوة بخطوة';
const _stage = 'الشرح بـ {Stage Mode}';
const _chip = 'مسار البيانات في {Chip View}';
const _run = 'التشغيل ونقط الوقوف';
const _edit = 'تعديل وحفظ الكود';
const _memory = 'عرض الـ {Memory} والـ {Stack}';
const _panels = 'ترتيب أجزاء الشاشة';
const _settings = 'إعدادات العرض';

final practiceSteps = <PracticeStep>[
  _press(
    _source,
    'اضغط {Examples} واختار {lecture06_addressing.asm}. ده مثال المحاضرة السادسة.',
    'example:$practiceExample',
    highlight: 'Examples',
  ),
  _press(_source, 'اضغط {Machine code} عشان تشوف الـ bytes اللي اتجمّعت لكل تعليمة.', 'Machine code'),
  _press(_source, 'اضغط {Symbols} وشوف عنوان {arr} اللي هنقرأ منه.', 'Symbols'),
  _press(_source, 'اضغط {Source} عشان ترجع للتعليمات. السطر الأزرق هو اللي هيتنفّذ بعد كده.', 'Source'),
  _key(
    _step,
    'اضغط سهم يمين {→} في الكيبورد. تعليمة {MOV} هتحط {1234h} في {AX}، والقيمة هتظهر بالأخضر.',
    LogicalKeyboardKey.arrowRight,
    highlight: 'Step',
  ),
  _key(_step, 'اضغط سهم شمال {←} في الكيبورد وراقب {AX} وهو بيرجع لقيمته القديمة.', LogicalKeyboardKey.arrowLeft),
  _press(_step, 'اضغط زرار {Step}. تقدر كمان تضغط {F8} في الكيبورد عشان تنفّذ تعليمة واحدة.', 'Step'),
  _press(_step, 'اضغط زرار {Back}. اختصار نفس الحركة في الكيبورد هو {F6}.', 'Back'),
  _key(
    _stage,
    'اضغط {S} في الكيبورد عشان تدخل {Stage Mode}. جرّب تشرح بسرعة {0.5 step/s} اللي ظاهرة فوق.',
    LogicalKeyboardKey.keyS,
    highlight: 'Stage',
  ),
  _key(
    _stage,
    'إنت دلوقتي في {Fetch}. اضغط {Space} في الكيبورد مرة عشان تروح لـ {Move}.',
    LogicalKeyboardKey.space,
    highlight: 'Next beat',
  ),
  _press(
    _stage,
    'ارجع لـ {Fetch} بسهم شمال {←} في الكيبورد. بعدها اضغط زرار {Next beat} وشوف {1234h} وهي بتروح لـ {AX}.',
    'Next beat',
    check: PracticeCheck.movementBeat,
  ),
  _press(
    _stage,
    'وإنت في {Move}، اضغط زرار {Replay} وشوف نفس القيمة وهي بتتحرك تاني لـ {AX}.',
    'Replay',
    check: PracticeCheck.movementBeat,
  ),
  _key(_stage, 'اضغط {H} في الكيبورد عشان تخفي مربع الشرح وتوسّع مساحة العرض.', LogicalKeyboardKey.keyH, highlight: 'Hide card'),
  _key(_stage, 'اضغط {H} في الكيبورد تاني عشان ترجّع مربع الشرح.', LogicalKeyboardKey.keyH, highlight: 'Show card'),
  _press(_stage, 'اضغط {+} جنب {Speed} وجرب سرعة أعلى.', '+'),
  _press(_stage, 'اضغط {−} عشان ترجع لـ {0.5 step/s} وقت الشرح.', '−'),
  _press(_stage, 'اضغط زرار {Quick} وبص على الشريط فوق. في التعليمة دي هتلاقي {Result} بس من غير حركة القيم.', 'Quick'),
  _key(
    _stage,
    'بعد ما تشوف {Result} في {Quick}، اضغط زرار {Off} وبعده {Space} في الكيبورد. هتشوف مرحلة {Move} من غير حركة.',
    LogicalKeyboardKey.space,
    highlight: 'Off',
    check: PracticeCheck.motionOff,
  ),
  _press(_stage, 'اختار {Full} عشان ترجّع كل أجزاء الشرح بالحركة.', 'Full'),
  _press(_stage, 'اضغط {Auto} عشان أجزاء الشرح تكمل ورا بعض.', 'Auto'),
  _press(_stage, 'اضغط {Auto} تاني عشان ترجع تتحكم في كل خطوة بنفسك.', 'Auto ✓'),
  _key(_stage, 'اضغط {Esc} في الكيبورد عشان تخرج من {Stage Mode}.', LogicalKeyboardKey.escape, highlight: 'Exit stage'),
  _key(
    _chip,
    'اضغط {C} في الكيبورد عشان تفتح {Chip View}. هنا بتشوف البيانات وهي ماشية بين أجزاء المعالج.',
    LogicalKeyboardKey.keyC,
    highlight: 'Chip',
  ),
  _press(_chip, 'اضغط {Next beat} وتابع مسار البيانات. سرعة البداية هنا كمان {0.5 step/s}.', 'Next beat'),
  _press(_chip, 'اضغط {Replay flow} عشان تعيد المسار من أوله.', 'Replay flow'),
  _press(_chip, 'اضغط {+} جنب {Speed} عشان تسرّع حركة البيانات.', '+'),
  _press(_chip, 'اضغط {−} عشان ترجع لسرعة الشرح {0.5 step/s}.', '−'),
  _press(_chip, 'اضغط {Light} عشان تجرّب خلفية فاتحة على الـ projector.', 'Light'),
  _press(_chip, 'اضغط {Dark} عشان ترجع للخلفية الغامقة.', 'Dark'),
  _press(_chip, 'اضغط {Reset} عشان ترجع لبداية المثال وإنت جوّه {Chip View}.', 'Reset'),
  _press(_chip, 'اضغط {Exit chip} عشان ترجع للشاشة الرئيسية.', 'Exit chip'),
  _press(_run, 'اضغط {Run} عشان التعليمات تمشي ورا بعض. {F9} في الكيبورد بيشغّل أو يوقّف.', 'Run'),
  const PracticeStep(_run, 'اضغط زرار {Pause} أو {F9} في الكيبورد عشان توقف مؤقتًا. لو المثال خلص، اضغط {Reset} وشغّله تاني.', [
    'Pause',
    (LogicalKeyboardKey.f9, false, false),
  ], target: 'Pause'),
  _press(_run, 'اضغط {Reset} عشان تبدأ المثال من الأول.', 'Reset'),
  _key(_run, 'اضغط {F2} في الكيبورد. هتظهر نقطة وقوف جنب التعليمة الجاية.', LogicalKeyboardKey.f2),
  _key(_run, 'اضغط {F2} في الكيبورد تاني عشان تشيل نقطة الوقوف.', LogicalKeyboardKey.f2),
  _press(_run, 'اضغط الدايرة في الهامش جنب {CALL show} عشان التنفيذ يقف عندها.', 'breakpoint:CALL'),
  const PracticeStep(
    _run,
    'اضغط زرار {Run} أو {F9} في الكيبورد واستنى لحد ما التنفيذ يقف عند {CALL show}.',
    [],
    target: 'Run',
    check: PracticeCheck.callBreakpoint,
  ),
  _press(_run, 'بعد ما التنفيذ يقف، اضغط {Over}. الإجراء {show} هيتنفّذ كله وهترجع لسطر {POP AX}.', 'Over'),
  _press(_run, 'اضغط {Screen} وشوف حرف {A} اللي طبعه الإجراء.', 'Screen', highlight: 'Screen'),
  _press(_run, 'جرّب {A+} و{A−} تحت {Screen text} لو عايز تكبّر أو تصغّر النص. بعدها اضغط {Stack}.', 'Stack'),
  _key(_edit, 'اضغط {E} في الكيبورد عشان تفتح الـ editor وتعدّل كود الـ assembly.', LogicalKeyboardKey.keyE, highlight: 'Edit'),
  _press(_edit, 'جرّب تكتب أي حاجة في الـ editor. مثلاً، ضيف {MOV AX, 1234H} في سطر لوحده بعد {ORG 100h}.', 'edit text'),
  _key(
    _edit,
    'جرّب حفظ نسخة التدريب بـ {Ctrl+S} في الكيبورد. زرار {Save} بيعمل نفس الحركة.',
    LogicalKeyboardKey.keyS,
    ctrl: true,
    highlight: 'Save',
  ),
  _key(
    _edit,
    'اضغط {Ctrl+E} في الكيبورد عشان تجهّز الكود للتنفيذ وتقفل الـ editor.',
    LogicalKeyboardKey.keyE,
    ctrl: true,
    highlight: 'Done',
  ),
  _press(_edit, 'اضغط {Open} عشان تفتح نسخة التدريب اللي حفظتها. في شغلك العادي الزرار بيفتح اختيار الملفات.', 'Open'),
  _press(_memory, 'في خانة {Go to} اكتب {arr} واضغط {Enter} في الكيبورد عشان تشوف بياناته في الـ {Memory}.', 'memory address'),
  _key(_memory, 'اضغط {M} في الكيبورد عشان تكبّر الـ {Memory} والـ {Stack}.', LogicalKeyboardKey.keyM),
  _press(_memory, 'اضغط {SS:SP} عشان تشوف عنوان أول قيمة في الـ {Stack}.', 'SS:SP'),
  _press(_memory, 'اضغط {Dec} عشان تعرض القيم بالنظام العشري.', 'Dec'),
  _press(_memory, 'اضغط {Hex} عشان ترجع للعرض بالـ hexadecimal.', 'Hex'),
  _key(_memory, 'اضغط {Esc} في الكيبورد عشان ترجع للعرض الكامل.', LogicalKeyboardKey.escape, highlight: '‹ Full view'),
  const PracticeStep(_panels, 'اضغط {Ctrl + +} في الكيبورد عشان تكبّر الكتابة في كل الأجزاء.', [
    (LogicalKeyboardKey.equal, true, false),
    (LogicalKeyboardKey.equal, true, true),
    (LogicalKeyboardKey.add, true, true),
    (LogicalKeyboardKey.add, true, false),
    (LogicalKeyboardKey.numpadAdd, true, false),
  ]),
  _key(
    _panels,
    'اضغط {Ctrl + −} في الكيبورد عشان تصغّر الكتابة في كل الأجزاء.',
    LogicalKeyboardKey.minus,
    ctrl: true,
    alternative: LogicalKeyboardKey.numpadSubtract,
  ),
  _press(_panels, 'اضغط {A+} تحت الكود عشان تكبّر سطور الـ assembly بس.', 'A+'),
  _press(_panels, 'اضغط {A−} تحت الكود عشان تصغّر السطور.', 'A−'),
  _press(_panels, 'اضغط جوّه {Memory} عشان تختار الجزء. هتشوف إطار أزرق ومقبض فوق.', 'panel:Memory'),
  _press(_panels, 'اسحب المقبض الأزرق اللي فوق {Memory} عشان تغيّر مكانه.', 'move panel'),
  _press(_panels, 'اسحب حافة {Memory} عشان تغيّر مساحة الجزء.', 'resize panel'),
  _press(_panels, 'اضغط {A+} على شريط {Move · Memory} عشان تكبّر الكتابة جوّه الجزء ده بس.', 'panel A+'),
  _press(_panels, 'اضغط {A−} على نفس الشريط عشان تصغّر الكتابة.', 'panel A−'),
  _press(_panels, 'اضغط {Hide} على نفس الشريط عشان تخفي {Memory}.', 'panel Hide'),
  _key(_panels, 'اضغط {Ctrl+Z} في الكيبورد عشان ترجع {Memory}.', LogicalKeyboardKey.keyZ, ctrl: true),
  _key(_panels, 'اضغط {Ctrl+Shift+Z} في الكيبورد عشان تعيد الإخفاء.', LogicalKeyboardKey.keyZ, ctrl: true, shift: true),
  _press(_settings, 'اضغط {Settings} عشان تظبّط شكل العرض.', 'Settings'),
  _press(_settings, 'تحت {Panels} اضغط {Memory} عشان ترجّعه. العلامة بتبيّن الأجزاء الظاهرة.', 'visibility:Memory'),
  _press(_settings, 'اخفِ {Flags} وشوف مكانها فاضي في المعاينة. بعدها اضغط زرار {Show all} عشان ترجع.', 'Show all'),
  _press(_settings, 'بص على مكان {Memory} في المعاينة. حرّكناها شوية للتجربة. اضغط زرار {Arrange now} وشوفها وهي بترجع مكانها.', 'Arrange now'),
  _press(_settings, 'شغّل {Auto-arrange} عشان الترتيب يتظبط تلقائي لما تخفي أو تظهر جزء.', 'Auto-arrange: off'),
  _press(_settings, 'اخفِ {Memory} وراقب مساحة {CPU registers} وهي بتتغيّر في المعاينة.', 'visibility:Memory'),
  _press(_settings, 'اضغط زرار {Show all} وراقب الترتيب لما {Memory} ترجع.', 'Show all'),
  _press(_settings, 'اضغط {Lock layout} عشان تثبّت أماكن الأجزاء.', 'Lock layout'),
  _press(_settings, 'اختار {Save and lock} في النافذة عشان تحفظ الترتيب وتقفله.', 'Save and lock'),
  _press(_settings, 'اضغط {Unlock layout} لو عايز تعدّل الترتيب تاني.', 'Unlock layout'),
  _press(_settings, 'جرّب {+} جنب {Stage Mode card} عشان تكبّر مربع الشرح في {Stage Mode}.', 'card +'),
  _press(_settings, 'اضغط {−} جنب {Stage Mode card} عشان تصغّر مربع الشرح.', 'card −'),
  _press(_settings, 'اضغط {+} جنب {Text size} عشان تكبّر الخط في كل الأجزاء من الإعدادات.', 'zoom +'),
  _press(_settings, 'اضغط {Reset every panel} عشان ترجع حجم كل الأجزاء والكود للحجم الأصلي.', 'Reset every panel'),
  _press(_settings, 'جرّب {Extra bold} تحت {Editor font weight} عشان تشوف خط الكود أتقل على الـ projector.', 'editor font:Extra bold'),
  _press(_settings, 'جرّب {High Contrast} عشان تختار ألوان أوضح وقت العرض.', 'High Contrast'),
  _press(_settings, 'اختار {80386 (real mode subset)} لو هتستخدم registers زي {EAX}.', '80386 (real mode subset)'),
  _press(_settings, 'اختار {8086} عشان ترجع لوضع المحاضرة.', '8086'),
  _press(_settings, 'اضغط {Diagnostics} لو محتاج تشوف رسائل التشغيل والأخطاء.', 'Diagnostics'),
  _press(_settings, 'افتح {Keys & about} عشان تراجع الاختصارات. تقدر تبدأ التدريب تاني من نفس المكان.', 'Keys & about'),
  _press(_settings, 'اضغط {Back} عشان ترجع للمثال.', '‹ Back'),
  _press(_settings, 'جرّب {Theme} من الشريط فوق عشان تبدّل الألوان بسرعة أثناء العرض.', 'Theme'),
  _key(_settings, 'اضغط {B} في الكيبورد لو محتاج تعتم شاشة العرض مؤقتًا.', LogicalKeyboardKey.keyB),
  _key(_settings, 'اضغط {B} في الكيبورد تاني عشان ترجع للعرض.', LogicalKeyboardKey.keyB),
];
