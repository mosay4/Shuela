// Original SHUELA tones (synthesized for the brand). Respect the user's sound setting; the
// platform's silent/DND mode is honoured by the notification channel and audio focus.
import 'package:audioplayers/audioplayers.dart';

enum Tone { send, receive, notify, success, splash, tap, ignite, day, night, whoosh, pop }

class Sounds {
  static bool enabled = true;
  static final _pool = <Tone, AudioPlayer>{};
  static Future<void> play(Tone t, {double volume = 0.55}) async {
    if (!enabled) return;
    try {
      final p = _pool[t] ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);
      await p.setAudioContext(AudioContext(android: const AudioContextAndroid(contentType: AndroidContentType.sonification, usageType: AndroidUsageType.assistanceSonification, audioFocus: AndroidAudioFocus.none), iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient)));
      await p.stop();
      await p.play(AssetSource('packages/shuela_ui/assets/sounds/${t.name}.wav'), volume: volume);
    } catch (_) {/* sound is decorative; never break the flow */}
  }
}
