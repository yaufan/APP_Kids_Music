import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/content.dart';
import '../core/game.dart';
import '../core/providers.dart';
import '../features/band/band_screen.dart';
import '../features/freeze/freeze_screen.dart';
import '../features/highlow/highlow_screen.dart';
import '../features/listen/listen_screen.dart';
import '../features/parent/parent_gate.dart';
import '../features/parent/parent_screen.dart';
import '../features/record/record_screen.dart';
import '../features/rest/rest_screen.dart';
import '../features/stage/stage_screen.dart';
import '../features/tap/tap_screen.dart';
import 'strings.dart';
import 'theme.dart';

Widget toyScreen(Toy t) => switch (t) {
      Toy.tap => const TapScreen(),
      Toy.band => const BandScreen(),
      Toy.freeze => const FreezeScreen(),
      Toy.highlow => const HighLowScreen(),
      Toy.record => const RecordScreen(),
      Toy.listen => const ListenScreen(),
    };

final routerProvider = Provider<GoRouter>((ref) {
  final resting = ref.read(gameProvider).resting(ref.read(clockProvider)());
  final router = GoRouter(
    initialLocation: resting ? '/rest' : '/',
    // Always start here, whatever page another app asks the phone to open.
    overridePlatformDefaultLocation: true,
    // A page that does not exist: the stage.
    onException: (_, _, router) => router.go('/'),
    redirect: (_, state) {
      final at = state.matchedLocation;
      if (at == '/parent' && !ParentPass.take()) return '/';
      final name = state.pathParameters['toy'];
      if (name != null) {
        final toy = Toy.values.asNameMap()[name];
        // Unknown, turned off, or not in the free version: back to the stage.
        if (toy == null || !ref.read(gameProvider).settings.opens(toy)) return '/';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, _) => const StageScreen()),
      GoRoute(path: '/toy/:toy', builder: (_, s) => toyScreen(Toy.values.byName(s.pathParameters['toy']!))),
      GoRoute(path: '/rest', builder: (_, _) => const RestScreen()),
      GoRoute(path: '/parent', builder: (_, _) => const ParentScreen()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class LittleMusicianApp extends ConsumerWidget {
  const LittleMusicianApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(gameProvider.select((g) => g.settings));
    ref.read(soundsProvider)
      ..music = settings.music
      ..effects = settings.sounds
      ..volume = settings.volume;
    return MaterialApp.router(
      title: Strings.appName,
      debugShowCheckedModeBanner: false,
      theme: NeonTheme.dark(),
      locale: const Locale('zh', 'TW'),
      supportedLocales: const [Locale('zh', 'TW')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
      builder: (_, child) => RestGuard(child: child ?? const SizedBox()),
    );
  }
}

/// Keeps the parent's play time (docs/design.md 「每次玩多久」): when the
/// sitting has gone on for the minutes they set, the lights go out one by
/// one; an hour later (or when a parent says so) play can go on. Time at
/// the parent gate and in parent mode is not the child's play time, and
/// neither is time with the app out of sight: nothing is checked then and
/// no rest starts. Away (or closed) for ten minutes counts as a rest;
/// closed for less, the sitting goes on where it was ([Sitting], saved
/// every [saveEvery] seconds and when the app goes out of sight). A phone
/// clock moved back gives no extra time and does not end a rest early. It
/// also counts today's minutes for the parent page (play time only).
class RestGuard extends ConsumerStatefulWidget {
  const RestGuard({super.key, required this.child});

  final Widget child;

  static const check = Duration(seconds: 2);
  static const awayIsRest = Sitting.keep;

  /// The sitting is saved this often (seconds).
  static const saveEvery = 30;

  @override
  ConsumerState<RestGuard> createState() => _RestGuardState();
}

class _RestGuardState extends ConsumerState<RestGuard> {
  Timer? _timer;
  AppLifecycleListener? _life;
  late final GoRouter _router;
  DateTime? _away;

  /// When a parent page (the gate, parent mode) was opened, and the time
  /// spent on them not given back to the child yet. Looked at the moment a
  /// page opens or closes, not only on the next check.
  DateTime? _parentSince;
  var _parentFor = Duration.zero;

  /// The phone's clock at the last check (to see it moved back).
  DateTime? _last;
  var _unsaved = 0;

  /// The play time used when today's minutes were last added to.
  var _usedSaved = Duration.zero;

  /// The clock (kept, so a page closing while the app itself closes can
  /// still be looked at).
  late final DateTime Function() _clock;

  DateTime get _now => _clock();

  String get _path => _router.routerDelegate.currentConfiguration.isEmpty ? '' : _router.state.matchedLocation;

  @override
  void initState() {
    super.initState();
    ref.read(sessionStartProvider);
    _clock = ref.read(clockProvider);
    _router = ref.read(routerProvider);
    // A sitting that goes on was counted before the app was closed.
    _usedSaved = ref.read(sessionStartProvider.notifier).usedAt(_now);
    _router.routerDelegate.addListener(_lookParent);
    ParentGatePage.showing.addListener(_lookParent);
    _timer = Timer.periodic(RestGuard.check, (_) => _check());
    _life = AppLifecycleListener(
      onHide: () {
        final now = _now;
        _away = now;
        _lookParent();
        _giveBackParent();
        _save(now);
      },
      onShow: () {
        final away = _away;
        _away = null;
        if (away != null) _back(away);
        _lookParent();
        _check();
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _life?.dispose();
    _router.routerDelegate.removeListener(_lookParent);
    ParentGatePage.showing.removeListener(_lookParent);
    super.dispose();
  }

  /// A page opened or closed (or the app went out of sight): time on a
  /// parent page starts or stops counting as the parent's.
  void _lookParent() {
    if (!mounted) return;
    final now = _now;
    if (_away == null && _parentOpen(_path)) {
      _parentSince ??= now;
      return;
    }
    final since = _parentSince;
    if (since == null) return;
    _parentSince = null;
    final d = now.difference(since);
    if (!d.isNegative) _parentFor += d;
  }

  /// Back from the background, gone since [away]: ten minutes or more is a
  /// rest (a new sitting); less is not the child's play time either, so the
  /// sitting goes on where it was (a clock moved back meanwhile makes the
  /// time gone negative and takes that back too).
  void _back(DateTime away) {
    final now = _now;
    final gone = now.difference(away);
    _last = now;
    if (gone >= RestGuard.awayIsRest) {
      ref.read(sessionStartProvider.notifier).restart();
      if (_parentSince != null) _parentSince = now;
      return;
    }
    _moveSitting(gone);
    final since = ref.read(gameProvider).restSince;
    if (gone.isNegative && since != null) ref.read(gameProvider.notifier).change((g) => g.copyWith(restSince: since.add(gone)));
  }

  /// Moves the sitting (and a parent page's start, so its time is not given
  /// back twice) by [d].
  void _moveSitting(Duration d) {
    ref.read(sessionStartProvider.notifier).shift(d);
    final p = _parentSince;
    if (p != null) _parentSince = p.add(d);
  }

  /// The time on parent pages is not played: the sitting starts that much
  /// later.
  void _giveBackParent() {
    if (_parentFor <= Duration.zero) return;
    ref.read(sessionStartProvider.notifier).shift(_parentFor);
    _parentFor = Duration.zero;
  }

  /// Keeps the sitting, so an app closed and opened again soon goes on,
  /// and adds the play time since the last time to today's minutes (only
  /// play: the sitting already leaves out parent mode and the background).
  void _save(DateTime now) {
    _unsaved = 0;
    final used = ref.read(sessionStartProvider.notifier).usedAt(now);
    final resting = ref.read(gameProvider).restSince != null;
    // A new sitting started since (a rest, or ten minutes away): all of it.
    final add = resting ? Duration.zero : (used >= _usedSaved ? used - _usedSaved : used);
    _usedSaved = used;
    ref.read(gameProvider.notifier).change((g) {
      var next = add > Duration.zero ? g.played(add, now) : g;
      if (!resting) next = next.copyWith(sitting: Sitting(used.inSeconds, now));
      return next;
    });
  }

  bool _parentOpen(String path) => path.startsWith('/parent') || ParentGatePage.showing.value > 0;

  void _check() {
    // Nothing while the app is out of sight (its timer can go on in the
    // background): that time is not played, and it is given back on return.
    if (!mounted || _away != null) return;
    final now = _now;
    final game = ref.read(gameProvider.notifier);
    // The phone's clock moved back: the sitting moves back with it, and so
    // does a rest (it neither ends early nor lasts longer).
    final last = _last;
    _last = now;
    if (last != null && now.isBefore(last)) {
      final back = now.difference(last);
      _moveSitting(back);
      final since = ref.read(gameProvider).restSince;
      if (since != null) game.change((g) => g.copyWith(restSince: since.add(back)));
    }
    // A rest that seems to start later than now (the clock was moved back
    // while the app was closed) starts now: at most an hour more.
    final since = ref.read(gameProvider).restSince;
    if (since != null && now.isBefore(since)) game.change((g) => g.copyWith(restSince: now));
    final g = ref.read(gameProvider);
    final router = _router;
    final path = _path;
    _lookParent();
    _giveBackParent();
    if (_parentOpen(path) || path.isEmpty) return;
    if (g.restSince != null) {
      if (g.resting(now)) {
        if (path != '/rest') router.go('/rest');
        return;
      }
      game.change((g) => g.playOn());
      ref.read(sessionStartProvider.notifier).restart();
      _save(now);
      if (path == '/rest') router.go('/');
      return;
    }
    if (path == '/rest') return;
    _unsaved += RestGuard.check.inSeconds;
    if (_unsaved >= RestGuard.saveEvery) _save(now);
    final over = ref.read(sessionStartProvider.notifier).usedAt(now) - Duration(minutes: g.settings.minutes);
    if (!over.isNegative) {
      _save(now);
      game.change((g) => g.rest(now));
      router.go('/rest');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
