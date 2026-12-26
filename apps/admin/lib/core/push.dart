// The administrator's phone notifications: registration and what opens on a tap.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../main.dart';
import '../screens/certificates.dart';
import '../screens/community.dart';
import '../screens/courses.dart';
import '../screens/exams.dart';
import '../screens/orders.dart';
import '../screens/store.dart';
import '../screens/students.dart';
import 'state.dart';

final phoneNotes = PhoneNotes(
  signedIn: () => AdminState.I.signedIn,
  register: (t) async => (await AdminState.I.api.post('/api/v1/admin/push-token', {'token': t, 'platform': 'android'}))['push'] == true,
  latest: () async => [
    for (final n in ((await AdminState.I.api.get('/api/v1/admin/feed')) as List).cast<Map>())
      (id: n['id'] as String, title: (n['title'] ?? '') as String, body: (n['body'] ?? '') as String, link: (n['link'] ?? '') as String, at: n['createdAt'] as int),
  ],
  onOpen: openPhoneNote,
  onNew: () { AdminState.I.refreshBadges(); AdminState.I.noteTick.value++; },
);

String? _waiting;

/// A tap may start the app: the link waits until the home page is there.
void openPhoneNote(String link) {
  final ctx = navKey.currentContext;
  if (ctx == null || !AdminState.I.signedIn) { _waiting = link; return; }
  openAdminLink(navKey.currentState!, link);
}

void openWaitingNote() {
  final l = _waiting; _waiting = null;
  if (l != null) Timer(const Duration(milliseconds: 350), () => openPhoneNote(l));
}

Future<void> openAdminLink(NavigatorState nav, String? link) async {
  final p = (link ?? '').split('/');
  final id = p.length > 1 ? p[1] : null;
  final Widget? page = switch (p.first) {
    'orders' => id == null ? const OrdersScreen() : OrderDetail(id: id),
    'support' => id == null ? const CommunityScreen() : SupportThreadScreen(id: id),
    'exams' => id == null ? const ExamsScreen() : ExamResultScreen(id: id),
    'courses' => id == null ? const CoursesScreen() : CourseEditor(courseId: id, initialTab: p.length > 2 && p[2] == 'reviews' ? 3 : 0),
    'requests' => RequestsScreen(initialTab: id == 'tools' ? 0 : id == 'name' ? 2 : 1),
    'students' => id == null ? const StudentsScreen() : StudentProfile(id: id),
    'certificates' => const CertificatesScreen(),
    'store' => id == null ? const StoreAdminScreen() : ToolEditor(toolId: id),
    _ => null,
  };
  if (page == null) return;
  await nav.push(shuelaRoute(page));
  AdminState.I.refreshBadges();
}
