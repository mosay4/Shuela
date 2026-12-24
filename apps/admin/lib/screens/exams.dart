// Submitted exams (owner board 10): the graded result, the student's answers against the correct ones,
// and when the student hears about it — by itself after the set hours, or now.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'courses.dart';

final _api = AdminState.I.api;

class ExamsScreen extends StatelessWidget {
  const ExamsScreen({super.key});
  @override
  Widget build(BuildContext context) => TabsPage(
        title: context.L('الاختبارات', 'Exams'),
        actions: [IconButton(tooltip: context.L('إعدادات الاختبار', 'Exam settings'), icon: const Icon(Icons.tune_rounded), onPressed: () => showExamSettings(context))],
        tabs: [
          (context.L('النتائج', 'Results'), const _List(status: 'pending'), (context.st.badges['exams'] ?? 0) as int),
          (context.L('أُرسلت', 'Sent'), const _List(status: 'sent'), 0),
          (context.L('الأسئلة', 'Questions'), const _Banks(), 0),
        ],
      );
}

/// When results and certificates go out, the pass mark and the number of tries. Students never see these.
Future<void> showExamSettings(BuildContext context) async {
  try {
    final v = ((await _api.get('/api/v1/admin/exam-settings')) as Map).cast<String, dynamic>();
    if (!context.mounted) return;
    String h(int n) => n == 0 ? context.L('فورًا', 'At once') : n % 24 == 0 && n >= 48 ? daysText(n ~/ 24, ar: context.st.ar) : context.L('$n ساعة', '$n h');
    await showFormSheet(context, title: context.L('إعدادات الاختبار', 'Exam settings'), initial: v, fields: [
      FieldSpec('resultDelayHours', context.L('تصل النتيجة بعد التسليم', 'Result after submission'), kind: FieldKind.number, choices: {for (final n in {0, 6, 12, 24, 48, v['resultDelayHours'] as int}) n: h(n)}),
      FieldSpec('certDelayHours', context.L('تصل الشهادة بعد النتيجة', 'Certificate after the result'), kind: FieldKind.number, choices: {for (final n in {0, 24, 72, 168, v['certDelayHours'] as int}) n: h(n)}),
      FieldSpec('passPct', context.L('نسبة النجاح', 'Pass mark'), kind: FieldKind.number, choices: {for (final n in {50, 60, 70, 80, 90, v['passPct'] as int}) n: '$n%'}),
      FieldSpec('attempts', context.L('عدد المحاولات', 'Tries'), kind: FieldKind.number, choices: const {1: '1', 2: '2', 3: '3', 5: '5'}),
    ], onSave: (x) => _api.put('/api/v1/admin/exam-settings', x));
  } catch (e) { if (context.mounted) showErr(context, e); }
}

/// Choose a course to edit its questions.
class _Banks extends StatelessWidget {
  const _Banks();
  @override
  Widget build(BuildContext context) => Loader<List>(
        load: () async => (await _api.get('/api/v1/admin/courses')) as List,
        builder: (context, all, reload) {
          final list = all.cast<Map>().where((c) => c['deletedAt'] == null).toList();
          return list.isEmpty ? emptyList(context.L('أضف دورة أولًا', 'Add a course first')) : ListView(padding: const EdgeInsets.all(16), children: [
            for (final c in list) GlassCard(margin: const EdgeInsets.only(bottom: 10), padding: EdgeInsets.zero, child: NavRow(icon: Icons.quiz_outlined, title: c['titleAr'] as String? ?? '', onTap: () => go(context, CourseEditor(courseId: c['id'] as String, initialTab: 2)))),
          ]);
        },
      );
}

class _List extends StatelessWidget {
  const _List({required this.status});
  final String status;
  @override
  Widget build(BuildContext context) => Loader<List>(
        load: () async => (await _api.get('/api/v1/admin/exams?status=$status')) as List,
        builder: (context, list, reload) => list.isEmpty
            ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: status == 'sent' ? context.L('لم تُرسل نتائج بعد', 'No results sent yet') : context.L('لا توجد اختبارات بانتظار الإرسال', 'Nothing is waiting'))])
            : ListView(padding: const EdgeInsets.all(16), children: [
                for (final a in list.cast<Map>()) GlassCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  onTap: () async { await go(context, ExamResultScreen(id: a['id'] as String)); AdminState.I.refreshBadges(); reload(); },
                  child: Row(children: [
                    Container(width: 58, height: 58, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: _tone(context, a['passed'] == 1).withValues(alpha: 0.1)), child: Text('${(a['scorePct'] as num).round()}%', style: TextStyle(fontWeight: FontWeight.w800, color: _tone(context, a['passed'] == 1)))),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${a['name']}', style: context.tt.titleMedium),
                      Text('${a['course']}', style: TextStyle(color: context.pal.muted, fontSize: 13)),
                      Text('${context.L('سُلّم', 'Submitted')} ${date(a['submittedAt'] as int, ar: context.st.ar, time: true)}', style: TextStyle(color: context.pal.muted, fontSize: 12)),
                    ])),
                    Icon(Icons.chevron_right_rounded, color: context.pal.muted),
                  ]),
                ),
              ]),
      );
}

Color _tone(BuildContext context, bool passed) => passed ? kSuccess : context.cs.primary;

class ExamResultScreen extends StatefulWidget {
  const ExamResultScreen({super.key, required this.id});
  final String id;
  @override
  State<ExamResultScreen> createState() => _ExamResultScreenState();
}

class _ExamResultScreenState extends State<ExamResultScreen> {
  bool _now = false, _busy = false;

  Future<void> _confirm(Future<void> Function() reload) async {
    if (!_now) {
      showToast(context, context.L('تبقى النتيجة على الإرسال التلقائي', 'The result stays automatic'), success: true);
      Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = true);
    try {
      await _api.post('/api/v1/admin/exams/${widget.id}/release');
      if (!mounted) return;
      Sounds.play(Tone.success, volume: 0.4);
      showToast(context, context.L('أُرسلت النتيجة وأُشعر الطالب', 'Sent, the student was notified'), success: true);
      await reload();
    } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('نتيجة الاختبار', 'Exam result'),
        body: Loader<Map>(
          load: () async => (await _api.get('/api/v1/admin/exams/${widget.id}')) as Map,
          builder: (context, a, reload) {
            final passed = a['passed'] == true;
            final tone = _tone(context, passed);
            final correct = a['correct'] as int, total = a['total'] as int;
            final sent = a['publishedAt'] as int?;
            final auto = a['availableAt'] as int?;
            Widget option(bool now, String title, String sub) {
              final on = _now == now;
              return Pressable(
                onTap: () => setState(() => _now = now),
                radius: 18,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: context.pal.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? context.cs.primary : context.pal.border, width: 1.5)),
                  child: Row(children: [
                    Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, color: on ? context.cs.primary : context.pal.muted),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: context.tt.titleMedium), Text(sub, style: TextStyle(color: context.pal.muted, fontSize: 13))])),
                  ]),
                ),
              );
            }
            return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
              GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.L('اسم الطالب', 'Student'), style: TextStyle(color: context.pal.muted, fontSize: 13)),
                Text('${a['name']}', style: context.tt.titleLarge),
                Text('${a['course']} • ${context.L('المحاولة', 'attempt')} ${a['attemptNo']}', style: TextStyle(color: context.pal.muted)),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: Text(passed ? context.L('اجتاز الاختبار', 'Passed') : context.L('لم يجتز الاختبار', 'Not passed'), style: TextStyle(color: tone, fontWeight: FontWeight.w800, fontSize: 16))),
                  Text('${(a['scorePct'] as num).round()}%', style: TextStyle(color: tone, fontWeight: FontWeight.w800, fontSize: 26)),
                ]),
                const SizedBox(height: 8),
                ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (a['scorePct'] as num) / 100, minHeight: 7, color: tone)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: Text('$correct ${context.L('إجابة صحيحة', 'correct')}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  Text('${total - correct} ${context.L('إجابة خاطئة', 'wrong')}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 4),
                Text('${context.L('حد النجاح', 'Pass mark')} ${a['passPct']}%', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
              ])),
              const SizedBox(height: 12),
              GlassCard(
                onTap: () => go(context, _AnswersScreen(name: '${a['name']}', review: (a['review'] as List).cast<Map>())),
                child: Row(children: [
                  Icon(Icons.fact_check_outlined, color: context.cs.primary),
                  const SizedBox(width: 12),
                  Expanded(child: Text(context.L('مراجعة إجابات الطالب', "Student's answers"), style: context.tt.titleMedium)),
                  Icon(Icons.chevron_right_rounded, color: context.pal.muted),
                ]),
              ),
              const SizedBox(height: 18),
              if (sent != null)
                GlassCard(child: Row(children: [
                  const Icon(Icons.check_circle_rounded, color: kSuccess), const SizedBox(width: 12),
                  Expanded(child: Text('${context.L('أُرسلت النتيجة للطالب', 'Sent to the student')}\n${date(sent, ar: context.st.ar, time: true)}', style: const TextStyle(fontWeight: FontWeight.w700, height: 1.6))),
                ]))
              else ...[
                Text(context.L('موعد إرسال النتيجة والشهادة', 'When to send the result and certificate'), style: context.tt.titleMedium),
                const SizedBox(height: 10),
                option(false, context.L('تلقائي بعد ${a['delayHours']} ساعة', 'Automatic after ${a['delayHours']} h'), auto == null ? context.L('من وقت تسليم الاختبار', 'from submission') : '${context.L('من وقت تسليم الاختبار', 'from submission')} — ${date(auto, ar: context.st.ar, time: true)}'),
                option(true, context.L('إرسال فوري', 'Send now'), context.L('إلغاء الانتظار وإشعار الطالب الآن', 'Skip the wait and notify the student now')),
                const SizedBox(height: 8),
                PrimaryButton(label: context.L('تأكيد موعد الإرسال', 'Confirm'), loading: _busy, onPressed: () => _confirm(reload)),
              ],
            ]);
          },
        ),
      );
}

class _AnswersScreen extends StatelessWidget {
  const _AnswersScreen({required this.name, required this.review});
  final String name;
  final List<Map> review;
  @override
  Widget build(BuildContext context) => AdminPage(
        title: name,
        body: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: review.length,
          itemBuilder: (context, i) {
            final q = review[i];
            final choices = (q['choices'] as List).cast<Map>();
            final ok = q['answer'] == q['correct'];
            return GlassCard(margin: const EdgeInsets.only(bottom: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, color: ok ? kSuccess : context.cs.primary),
                const SizedBox(width: 10),
                Expanded(child: Text('${i + 1}. ${(q['text'] as Map)['ar']}', style: context.tt.titleSmall?.copyWith(height: 1.6))),
              ]),
              const SizedBox(height: 8),
              for (var j = 0; j < choices.length; j++) () {
                final id = choices[j]['id'];
                final right = id == q['correct'], mine = id == q['answer'];
                final c = right ? kSuccess : mine ? context.cs.primary : null;
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(color: c?.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: c ?? context.pal.border)),
                  child: Row(children: [
                    if (q['kind'] != 'tf') ...[Text('ABCDEF'[j % 6], style: TextStyle(fontWeight: FontWeight.w800, color: c ?? context.pal.muted)), const SizedBox(width: 10)],
                    Expanded(child: Text('${choices[j]['ar']}', style: TextStyle(color: c, fontWeight: c == null ? null : FontWeight.w700))),
                    if (right || mine) Text(right && mine ? context.L('إجابة الطالب صحيحة', "student's, correct") : right ? context.L('الصحيحة', 'correct') : context.L('إجابة الطالب', "student's"), style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                );
              }(),
              if (q['answer'] == null) Text(context.L('لم يُجب الطالب عن هذا السؤال', 'Not answered'), style: TextStyle(color: context.pal.notice, fontSize: 12.5)),
            ]));
          },
        ),
      );
}
