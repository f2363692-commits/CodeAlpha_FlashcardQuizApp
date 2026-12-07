# 17 — تدقيق هندسة الحركة والفيزياء (`Motion Engineering Audit — Phase D`)

تم فحص جميع المتحكمات والمحاكيات الفيزيائية في `mobile/lib/core/motion/` و`mobile/lib/core/widgets/`:

---

## 1. جرد آليات الحركة الفيزيائية والاستيفاء

| المكوّن | الملف والسطور | آلية الحركة الفعلية | Trigger | إدارة العمر والتنظيف (`dispose`) | استراتيجية التحديث (Rebuild Isolation) | سلوك `reduceMotion` |
|---|---|---|---|---|---|---|
| `AppSprings` | `motion_physics.dart:8-42` | `SpringSimulation(snappy/gentle/elastic)` | استدعاءات المكونات | ن/م | يقود متحكمات `unbounded` | تتجاوزه المكونات مباشرة إلى القيمة الهدف |
| `LiquidCopyButton` | `liquid_copy_button.dart:32-110` | `AnimationController.unbounded` + `SpringSimulation` + `AnimatedSwitcher` | `onTap` + مؤقت `1600 ms` | `_resetTimer?.cancel()` و`_controller.dispose()` | `RepaintBoundary` + `CustomPaint(repaint: _controller)` (لا يعيد بناء الأب إلا عند تغيّر `_copied`) | يقفز `value = 1.0`/`0.0` فورًا |
| `HoldToDeleteButton` | `hold_to_delete_button.dart:31-145` | `_holdCtrl` خطي (`900 ms`) + `_scaleCtrl` بزنبرك `elastic`/`snappy` | `onTapDown` / `onTapUp` / `onTapCancel` | يتخلص من المتحكمين بأمان | `RepaintBoundary` + `AnimatedBuilder` يغلف `child` ثابت + `CustomPaint(repaint: _holdCtrl)` | نقرة واحدة تكمل الفعل فورًا |
| `SlideToConfirm` | `slide_to_confirm.dart:32-190` | سحب أفقي مع ارتداد `SpringSimulation` (`elastic` عند الإلغاء، `snappy` عند التأكيد) | `onHorizontalDragUpdate`/`End` | `_dragCtrl.dispose()` | `RepaintBoundary` + `AnimatedBuilder` على التدرج والمسار فقط | نقرة واحدة (`onTap`/`Semantics.onTap`) تكمل الفعل فورًا |
| `VoiceNoteVisualizer` | `voice_note_visualizer.dart:35-110` | `_waveCtrl.repeat(1400 ms)` + `_ampCtrl(240 ms)` | تغيّر `isPlaying` | `_waveCtrl.dispose()` و`_ampCtrl.dispose()`؛ يتوقف فور التوقف المؤقت | `RepaintBoundary` + `CustomPaint(repaint: Listenable.merge([wave, amplitude]))` (صفر إعادة بناء للشجرة) | أعمدة ساكنة عند نسبة `0.65` دون ticker |
| `ElasticSlider` | `elastic_slider.dart:36-150` | `_stretchCtrl.unbounded` + `AppSprings.elastic` للارتداد عند الحواف | `onHorizontalDragStart/Update/End` + `onTapDown` | `_stretchCtrl.dispose()` | `RepaintBoundary` + `CustomPaint(repaint: _stretchCtrl)` | يلغي التمدد الجانبي ويضبط القيمة مباشرة |
| `ShareBloomButton` | `share_bloom_button.dart:28-80` | `_bloomCtrl.unbounded` + `AppSprings.elastic` | `IconButton.onPressed` | `_bloomCtrl.dispose()` مع فحص `mounted` | `RepaintBoundary` + `CustomPaint(repaint: _bloomCtrl)` | يتجاوز الأنميشن وينفّذ `onPressed` مباشرة |
| `LiveSearchBar` | `live_search_bar.dart:27-95` | `AnimatedContainer` + `AnimatedScale` + `AnimatedSwitcher` (`220 ms`) | تغيّر تركيز `_focusNode` أو `query` | يزيل المستمع `_focusNode.removeListener` و`_focusNode.dispose()` | يعيد بناء شريط البحث وحده عند تغيّر التركيز فقط | `Duration.zero` |
| `AnimatedStepper` | `animated_stepper.dart:28-115` | `_progressCtrl.unbounded` + `AppSprings.snappy` | تغيّر `currentStep` أو `totalSteps` | `_progressCtrl.dispose()` | `RepaintBoundary` + `CustomPaint(repaint: _progressCtrl)` | يضبط النسبة مباشرة بدون استيفاء |
| `InteractiveThemeSwitch` | `interactive_theme_switch.dart:31-185` | `_morphCtrl.unbounded` + `AppSprings.gentle` | `onTap` + تغيّر `widget.value` | `_morphCtrl.dispose()` | `RepaintBoundary` حول `_SunMoonPainter` و`_ThemePillThumb` | يقفز `value` فورًا إلى `0.0` أو `1.0` |
| `MetaballShaderBanner` | `optical_glass.dart:115-210` | `AnimationController(1400 ms)` إلى توازن هادئ (`0.28`) افتراضيًا أو `repeat(12 s)` عند `continuous: true` | `didChangeDependencies` | `_controller.dispose()` | `RepaintBoundary` + `CustomPaint(repaint: _controller)` | يوقف المتحكم ويثبت الطور على `0.25` |
| `ShimmerEffect` | `shimmer_skeleton.dart:22-79` | `AnimationController(1450 ms, Curves.easeInOut).repeat()` | أثناء تحميل البيانات المفقودة فقط | `_controller.dispose()` | `AnimatedBuilder(child: widget.child)` يعيد رسم قناع التدرج دون إعادة بناء الـ child | يرجع `widget.child` الثابت بلا Ticker |

---

## 2. تقييم الإلغاء، الأمان، والأداء

- **أمان التخلص (`Disposal Safety`):** كل `State` تستعمل `AnimationController`, `FocusNode`, أو `Timer` تنظف مواردها داخل `dispose()` وتتحقق من `mounted` قبل استدعاء `setState` أو تعديل القيم بعد عمليات غير متزامنة.
- **ملاحظة خاصة في `ShareBloomButton` (`share_bloom_button.dart:41-55`):** ينتظر `await AppSprings.animate(...)` قبل فتح ورقة المشاركة `widget.onPressed()`, وهو ما يؤخر فتح ورقة مشاركة النظام بنحو ~350ms ليظهر تأثير البتلات أولًا؛ يمكن إطلاق الورقة فورًا بالتوازي لمن أراد استجابة فورية (**`P3` — ملاحظة تحسينية**).
- **نتيجة التحديث الإطاري:** لم يُرصد أي `setState(() {})` داخل مستمعي الإطارات في أي مكوّن حركة؛ جميع الحلقات متصلة بـ `CustomPainter(repaint: ...)` أو `AnimatedBuilder` المقيّد على `RepaintBoundary`.
