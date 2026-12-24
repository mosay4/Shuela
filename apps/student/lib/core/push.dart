// Connects the phone's notifications to this app: registration, what opens on a tap, and refreshing the
// screen the moment something arrives (a refused payment gives the subscribe button back at once).
import 'dart:async';
import 'package:shuela_ui/shuela_ui.dart';
import '../main.dart';
import '../screens/pages.dart';
import 'app_state.dart';

final phoneNotes = PhoneNotes(
  signedIn: () => AppState.I.signedIn,
  register: (t) async => (await AppState.I.api.post('/api/v1/me/push-token', {'token': t, 'platform': 'android'}))['push'] == true,
  latest: () async => [
    for (final n in (((await AppState.I.api.get('/api/v1/notifications'))['items'] as List?) ?? const []).cast<Map>())
      (id: n['id'] as String, title: (n['title'] ?? '') as String, body: (n['body'] ?? '') as String, link: (n['link'] ?? '') as String, at: n['createdAt'] as int),
  ],
  onOpen: openNoteLink,
  onNew: () { AppState.I.refreshHome().catchError((_) {}); AppState.I.noteTick.value++; },
  quiet: () => AppState.I.inExam,
);

String? _waiting;

/// The splash is still on screen on a cold start: the link waits until the home page is there.
void openNoteLink(String link) {
  final ctx = shellContext;
  if (ctx == null || !ctx.mounted) { _waiting = link; return; }
  if (AppState.I.inExam) return;
  openTarget(ctx, link);
}

void openWaitingLink() {
  final l = _waiting; _waiting = null;
  if (l != null) Timer(const Duration(milliseconds: 350), () => openNoteLink(l));
}
