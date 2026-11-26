import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:little_musician/app/strings.dart';
import 'package:little_musician/core/content.dart';
import 'package:little_musician/core/game.dart';
import 'package:little_musician/core/voice.dart';
import 'package:little_musician/features/parent/parent_gate.dart';

import 'helpers.dart';

/// The screens as a child (and a parent) uses them: the back key, the app
/// out of sight, the play time, the parent pages, sounds that must not pile
/// up, and the phone's voice.
void main() {
  Future<void> minutes(TestApp app, int m) async {
    for (var i = 0; i < m; i++) {
      app.now = app.now.add(const Duration(minutes: 1));
      await app.settle(2100);
    }
  }

  group('the back key never closes the app', () {
    testWidgets('a toy and parent mode go to the stage; the stage and the rest stay', (tester) async {
      final app = await TestApp.start(tester);
      expect(await app.back(), isFalse);
      expect(app.location, '/');
      for (final t in Toy.values) {
        await app.tapKey('toy-${t.name}', ms: 800);
        expect(app.location, '/toy/${t.name}');
        expect(await app.back(), isFalse, reason: t.name);
        expect(app.location, '/', reason: 'like the 回舞台 button');
      }
      ParentPass.grant();
      app.go('/parent');
      await app.settle();
      expect(await app.back(), isFalse);
      expect(app.location, '/');
      await app.tapLabel(Strings.parent, ms: 800);
      expect(find.byType(ParentGatePage), findsOneWidget);
      expect(await app.back(), isFalse);
      expect(find.byType(ParentGatePage), findsNothing, reason: 'the gate closes');
      app.change((g) => g.rest(app.now));
      await app.settle(2100);
      expect(app.location, '/rest');
      expect(await app.back(), isFalse);
      expect(app.location, '/rest');
      await app.end();
    });
  });

  group('out of sight', () {
    testWidgets('音樂木頭人 waits: no stops and nothing said; back in sight it starts again with the music', (tester) async {
      final app = await TestApp.start(tester);
      await app.tapKey('toy-freeze', ms: 800);
      app.voice.said.clear();
      app.sounds.played.clear();
      app.hide();
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      expect(app.voice.said, isEmpty, reason: 'no 「要停囉」 or 「停！」 to an empty room');
      expect(app.sounds.played, isNot(contains('freeze_stop')));
      app.show();
      await app.settle(600);
      expect(app.sounds.musicNow, Music.freeze, reason: 'the music is back');
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(app.voice.said, anyOf(contains(Strings.stop), contains(Strings.stopSoon)), reason: 'the game goes on');
      expect(app.voice.said, isNot(contains(Strings.still)), reason: 'no cheer for the time away');
      await app.end();
    });

    testWidgets('nothing is said while the app is out of sight', (tester) async {
      final app = await TestApp.start(tester);
      app.hide();
      await app.tapKey('toy-listen', ms: 800);
      await app.settle(2000);
      expect(app.voice.said.where((l) => l.contains(Strings.listenAsk)), isEmpty);
      app.show();
      await app.end();
    });
  });

  group('play time', () {
    testWidgets('time in parent mode and at the gate is not play time, nor in today\'s minutes', (tester) async {
      final app = await TestApp.start(tester);
      await minutes(app, 8);
      ParentPass.grant();
      app.go('/parent');
      await app.settle();
      await minutes(app, 4);
      app.go('/');
      await app.settle();
      await app.tapLabel(Strings.parent, ms: 800);
      expect(find.byType(ParentGatePage), findsOneWidget);
      await minutes(app, 4);
      await tester.tap(find.byTooltip(Strings.cancel));
      await app.settle(800);
      await minutes(app, 5);
      expect(app.location, '/', reason: '13 minutes played');
      await minutes(app, 3);
      expect(app.location, '/rest');
      expect(app.game.today!.seconds, inInclusiveRange(14 * 60, 16 * 60 + 30), reason: 'today counts play only');
      await app.end();
    });

    testWidgets('out of sight is not play time, and no rest starts then; ten minutes away is a new sitting', (tester) async {
      final app = await TestApp.start(tester);
      await minutes(app, 10);
      app.hide();
      app.now = app.now.add(const Duration(minutes: 9));
      await app.settle(4000);
      expect(app.location, '/', reason: 'no rest while out of sight');
      app.show();
      await app.settle(2100);
      await minutes(app, 4);
      expect(app.location, '/', reason: '14 minutes played');
      app.hide();
      app.now = app.now.add(const Duration(minutes: 10));
      await app.settle(2100);
      app.show();
      await minutes(app, 14);
      expect(app.location, '/', reason: 'a new sitting');
      await minutes(app, 2);
      expect(app.location, '/rest');
      await app.end();
    });

    testWidgets('a phone clock moved back gives no extra time and does not end a rest early', (tester) async {
      final app = await TestApp.start(tester);
      await minutes(app, 10);
      app.now = app.now.subtract(const Duration(hours: 1));
      await app.settle(2100);
      await minutes(app, 6);
      expect(app.location, '/rest');
      app.now = app.now.subtract(const Duration(hours: 2));
      await app.settle(2100);
      expect(app.location, '/rest', reason: 'still resting');
      app.now = app.now.add(const Duration(minutes: 50));
      await app.settle(2100);
      expect(app.location, '/rest');
      app.now = app.now.add(const Duration(minutes: 11));
      await app.settle(4200);
      expect(app.location, '/', reason: 'an hour later');
      await app.end();
    });

    testWidgets('closed and opened again within ten minutes, the sitting goes on; later it starts afresh', (tester) async {
      var app = await TestApp.start(tester);
      await minutes(app, 10);
      app.hide();
      final saved = Game.fromJson(app.store.saved);
      expect(saved.sitting!.played, closeTo(600, 5));
      final seen = app.now;
      await app.end();
      app.show();

      app = await TestApp.start(tester, game: saved, now: seen.add(const Duration(minutes: 3)));
      await app.settle(2100);
      await minutes(app, 4);
      expect(app.location, '/');
      await minutes(app, 2);
      expect(app.location, '/rest', reason: 'the same sitting went on');
      await app.end();

      app = await TestApp.start(tester, game: saved, now: seen.add(const Duration(minutes: 12)));
      await app.settle(2100);
      await minutes(app, 14);
      expect(app.location, '/', reason: 'closed long enough: a new sitting');
      await app.end();
    });

    testWidgets('a rest is kept when the app is closed, and a rest in the future starts now', (tester) async {
      var app = await TestApp.start(tester, game: const Game().rest(DateTime(2026, 11, 15, 9, 40)));
      expect(app.location, '/rest');
      await app.end();
      app = await TestApp.start(tester, game: const Game().rest(DateTime(2026, 11, 16, 10)));
      expect(app.location, '/rest', reason: 'the clock was moved back');
      await app.settle(2100);
      expect(app.game.restSince, app.now, reason: 'at most an hour from now');
      await app.end();
    });
  });

  group('the parent pages', () {
    testWidgets('out of sight, the gate and parent mode close and the pass is used up', (tester) async {
      final app = await TestApp.start(tester);
      await app.tapLabel(Strings.parent, ms: 800);
      expect(find.byType(ParentGatePage), findsOneWidget);
      app.hide();
      await app.settle();
      app.show();
      await app.settle(1500);
      expect(find.byType(ParentGatePage), findsNothing);
      ParentPass.grant();
      app.go('/parent');
      await app.settle();
      app.hide();
      await app.settle();
      app.show();
      await app.settle(1500);
      expect(app.location, '/');
      app.go('/parent');
      await app.settle();
      expect(app.location, '/', reason: 'the gate has to be answered again');
      await app.end();
    });

    testWidgets('they close after five minutes without a touch', (tester) async {
      final app = await TestApp.start(tester);
      ParentPass.grant();
      app.go('/parent');
      await app.settle();
      await tester.pump(const Duration(minutes: 4));
      await tester.tap(find.byKey(const ValueKey('level-big')));
      await tester.pump(const Duration(minutes: 4));
      expect(app.location, '/parent', reason: 'touched four minutes ago');
      await tester.pump(const Duration(minutes: 1, seconds: 5));
      await app.settle(1500);
      expect(app.location, '/');
      await app.tapLabel(Strings.parent, ms: 800);
      await tester.pump(const Duration(minutes: 5, seconds: 5));
      await app.settle(1500);
      expect(find.byType(ParentGatePage), findsNothing);
      await app.end();
    });

    testWidgets('the gate\'s lock grows (1, 5, 15 minutes), is kept when the app is closed, and a right answer resets it', (tester) async {
      const digits = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
      int answer() {
        final q = RegExp(r'(\S) 加 (\S) 等於').firstMatch(tester.widgetList<Text>(find.textContaining('等於多少')).first.data!)!;
        return digits.indexOf(q.group(1)!) + digits.indexOf(q.group(2)!);
      }

      Future<void> wrongThree(TestApp app) async {
        for (var i = 0; i < 3; i++) {
          // Zeros are never the answer (it is 6 to 18): one per digit asked for.
          for (var d = '${answer()}'.length; d > 0; d--) {
            await tester.tap(find.byKey(const ValueKey('gate-key-0')).last);
            await tester.pump();
          }
          await app.settle(200);
        }
      }

      var app = await TestApp.start(tester);
      await app.tapLabel(Strings.parent, ms: 800);
      await wrongThree(app);
      expect(app.game.gate.leftAt(app.now), const Duration(minutes: 1));
      final saved = Game.fromJson(app.store.saved);
      await app.end();

      app = await TestApp.start(tester, game: saved);
      await app.tapLabel(Strings.parent, ms: 800);
      expect(find.textContaining('秒再試'), findsOneWidget, reason: 'still locked after closing the app');
      app.now = app.now.add(const Duration(minutes: 1, seconds: 1));
      await app.settle(1200);
      await wrongThree(app);
      expect(app.game.gate.leftAt(app.now), const Duration(minutes: 5));
      expect(find.textContaining('5 分鐘'), findsOneWidget);
      app.now = app.now.add(const Duration(minutes: 5, seconds: 1));
      await app.settle(1200);
      await wrongThree(app);
      expect(app.game.gate.leftAt(app.now), const Duration(minutes: 15));
      app.now = app.now.subtract(const Duration(days: 30));
      await app.settle(1200);
      expect(app.game.gate.leftAt(app.now), lessThanOrEqualTo(const Duration(minutes: 15)), reason: 'a clock moved back does not lock it for ever');
      app.now = app.now.add(const Duration(minutes: 15, seconds: 2));
      await app.settle(1200);
      expect(app.game.gate.lockedNow(app.now), isFalse);
      for (final d in '${answer()}'.split('')) {
        await tester.tap(find.byKey(ValueKey('gate-key-$d')).last);
        await tester.pump();
      }
      await app.settle(800);
      expect(app.game.gate.misses, 0);
      expect(app.game.gate.lockouts, 0, reason: 'a right answer starts it all again');
      await app.end();
    });
  });

  group('sounds that must not pile up', () {
    testWidgets('高低快慢: each speed\'s bird song replaces the one before, and stops when the toy is left', (tester) async {
      final app = await TestApp.start(tester, game: const Game(settings: Settings(level: Level.big)));
      await app.tapKey('toy-highlow', ms: 800);
      final knob = app.centre('speed-knob');
      await app.drag(knob, knob + const Offset(200, 0));
      expect(app.sounds.clip, 'band_bird_fast', reason: 'played as a clip: a new one replaces it');
      await app.drag(app.centre('speed-knob'), app.centre('speed-knob') - const Offset(400, 0));
      expect(app.sounds.clip, 'band_bird_slow');
      await app.tapKey('home', ms: 800);
      expect(app.sounds.clip, isNull, reason: 'the song stops with the toy');
      await app.end();
    });

    testWidgets('聽聽看: a sound again replaces the one before; the next question waits for the line and stops the last sound', (tester) async {
      final app = await TestApp.start(tester);
      await app.tapKey('toy-listen', ms: 800);
      await app.settle(1600);
      final asked = app.sounds.clip!;
      final answer = StreetSound.values.firstWhere((s) => s.sound == asked);
      final wrong = StreetSound.values.firstWhere((s) => s != answer && find.byKey(ValueKey('choice-${s.name}')).evaluate().isNotEmpty);
      await app.tapKey('choice-${wrong.name}', ms: 300);
      await app.tapKey('choice-${wrong.name}', ms: 1800);
      expect(app.sounds.clip, asked, reason: 'played again, one at a time');
      final slow = Completer<void>();
      app.voice.hold = slow.future;
      await app.tapKey('choice-${answer.name}', ms: 600);
      final stops = app.sounds.clipStops;
      await app.settle(6000);
      expect(find.textContaining(Strings.listenAsk), findsNothing, reason: 'the line is still being said');
      slow.complete();
      app.voice.hold = null;
      await app.settle(800);
      expect(app.sounds.clipStops, greaterThan(stops), reason: 'the last sound stops before the next question');
      expect(app.voice.said.last, Strings.listenAsk);
      await app.end();
    });

    testWidgets('a song from a tape on the stage stops when a toy opens', (tester) async {
      final app = await TestApp.start(tester, game: Game(songs: [Song(instrument: Instrument.xylo, notes: const [0, 1, 2, 3, 4, 3, 2, 1], colour: 0, made: DateTime(2026, 11, 15))]));
      await app.tapKey('stage-tape-0', ms: 400);
      expect(app.sounds.song, isNotEmpty);
      await app.tapKey('toy-tap', ms: 800);
      expect(app.sounds.song, isEmpty);
      await app.end();
    });
  });

  testWidgets('the phone voice: only the newest line asked for while it sets up, nothing after a stop', (tester) async {
    const channel = MethodChannel('flutter_tts');
    final calls = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method == 'speak' ? 'speak:${call.arguments}' : call.method);
      if (call.method == 'awaitSpeakCompletion') await Future<void>.delayed(const Duration(milliseconds: 80));
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.runAsync(() async {
      final voice = SystemVoice();
      addTearDown(voice.dispose);
      final hello = voice.say('歡迎來到舞台');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final next = voice.say('小熊來唱歌了');
      await Future.wait([hello, next]);
      expect([for (final c in calls) if (c.startsWith('speak:')) c], ['speak:小熊來唱歌了']);
      expect(calls.indexOf('setLanguage'), lessThan(calls.indexOf('speak:小熊來唱歌了')));
      calls.clear();
      final left = voice.say('停！');
      await voice.stop();
      await left;
      expect(calls.where((c) => c.startsWith('speak:')), isEmpty);
    });
  });
}
