// Control-centre pages (about/terms/privacy/custom) and the single navigation dispatcher used by
// banners, page buttons, notifications and configurable elements.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'auth.dart';
import 'course.dart';
import 'farouq.dart';
import 'learn.dart';
import 'notifications.dart';
import 'shell.dart';
import 'store.dart';
import 'support.dart';
import 'transfer.dart';
import 'exam.dart';
import 'certificates.dart';

/// Routes a target such as `course:ID`, `category:ID`, `page:about`, `my_courses`, `result:ATTEMPT`.
Future<void> openTarget(BuildContext context, String? target) async {
  if (target == null || target.isEmpty) return;
  final i = target.indexOf(':');
  final kind = i < 0 ? target : target.substring(0, i);
  final id = i < 0 ? '' : target.substring(i + 1);
  final app = AppState.I;
  switch (kind) {
    case 'course':
    case 'open_course':
      if (app.subscription(id) != null) { await go(context, LearnScreen(courseId: id)); } else { await go(context, CourseScreen(courseId: id)); }
    case 'learn':
      await go(context, LearnScreen(courseId: id));
    case 'course_details':
      await go(context, CourseScreen(courseId: id));
    case 'category':
    case 'open_category': // packages were removed from the app: older banners land on the course list
      Shell.open(Shell.home);
    case 'store':
    case 'open_store':
      Shell.open(Shell.store);
    case 'my_tools':
    case 'open_my_tools':
      Shell.open(Shell.store, myTools: true);
    case 'tool':
      await go(context, ToolScreen(toolId: id));
    case 'transfer':
      await openTransfer(context);
    case 'my_courses':
    case 'open_my_courses':
      Shell.open(Shell.courses);
    case 'certificates':
    case 'open_certificates':
      Shell.open(Shell.certificates);
    case 'open_account':
      Shell.openAccount();
    case 'support':
    case 'open_support':
      await go(context, const SupportScreen());
    case 'farouq':
    case 'open_farouq':
      await openFarouqHome(context);
    case 'notifications':
    case 'open_notifications':
      await go(context, const NotificationsScreen());
    case 'page':
    case 'open_page':
      await go(context, InfoPage(pageId: id));
    case 'open_login':
      await go(context, const LoginScreen());
    case 'result':
      await go(context, ResultScreen(attemptId: id));
    case 'certificate':
      await go(context, CertificateScreen(code: id));
    case 'order':
    case 'subscription':
      if (id.isNotEmpty && app.course(id) != null) await go(context, LearnScreen(courseId: id));
    case 'continue_learning':
      final lw = (app.home?['lastWatch'] as List?) ?? const [];
      if (lw.isNotEmpty) await go(context, LearnScreen(courseId: lw.first['courseId'] as String, resumeLessonId: lw.first['lessonId'] as String?));
    default:
      break;
  }
}

const _defaultPages = {
  'about': {
    'title': {'ar': 'عن المؤسسة', 'en': 'About us'},
    'ar': 'مؤسسة شعلة التعليمية منصة تعليمية تقدّم دورات احترافية مسجّلة مع مستشار تعليمي ذكي (فاروق) يرافقك في كل درس، واختبار نهائي وشهادة قابلة للتحقق.',
    'en': 'SHUELA Education offers professional recorded courses with Farouq, an AI learning advisor, a final exam and a verifiable certificate.',
  },
  'terms': {
    'title': {'ar': 'الشروط والأحكام', 'en': 'Terms & Conditions'},
    'ar': 'ستنشر الإدارة نص الشروط والأحكام المعتمد هنا من مركز التحكم.',
    'en': 'The approved terms will be published here from the control centre.',
  },
  'privacy': {
    'title': {'ar': 'سياسة الخصوصية', 'en': 'Privacy Policy'},
    'ar': 'ستنشر الإدارة نص سياسة الخصوصية المعتمد هنا من مركز التحكم.',
    'en': 'The approved privacy policy will be published here from the control centre.',
  },
};

class InfoPage extends StatelessWidget {
  const InfoPage({super.key, required this.pageId});
  final String pageId;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final custom = ((app.config['pages'] as Map?)?[pageId] as Map?)?.cast<String, dynamic>();
    final def = _defaultPages[pageId];
    final title = custom != null ? s.pick(custom['title']) : (def != null ? s.pick(def['title']) : '');
    final blocks = custom != null ? ((custom['blocks'] as List?) ?? const []).cast<Map>() : [if (def != null) {'kind': 'text', 'ar': def['ar'], 'en': def['en']}];
    return Scaffold(
      appBar: ShuelaTopBar(title: title),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          for (var i = 0; i < blocks.length; i++)
            Reveal(
              delayMs: 40 * i,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: switch (blocks[i]['kind']) {
                  'image' => ClipRRect(borderRadius: BorderRadius.circular(context.pal.radius), child: NetPicture(app.media(blocks[i]['file'] as String?, w: 960))),
                  'button' => PrimaryButton(label: s.pick(blocks[i]), onPressed: () => openTarget(context, blocks[i]['action'] == 'open_page' ? 'page:${blocks[i]['target']}' : (blocks[i]['target'] != null ? '${blocks[i]['action']}:${blocks[i]['target']}' : blocks[i]['action'] as String?))),
                  _ => GlassCard(child: SelectableText(s.pick(blocks[i]), style: context.tt.bodyLarge?.copyWith(height: 1.8))),
                },
              ),
            ),
        ],
      ),
    );
  }
}
