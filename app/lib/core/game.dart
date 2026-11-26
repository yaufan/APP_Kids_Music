import 'dart:math' as math;

import 'content.dart';

/// What the parent set (docs/design.md 「家長模式」).
class Settings {
  const Settings({
    this.level = Level.small,
    this.minutes = 15,
    this.off = const {},
    this.music = true,
    this.sounds = true,
    this.voice = true,
    this.english = false,
    this.volume = 0.7,
    this.full = true,
  });

  final Level level;

  /// How long one sitting may be before a rest.
  final int minutes;

  /// Toys the parent turned off (the drums at night…).
  final Set<Toy> off;
  final bool music;
  final bool sounds;
  final bool voice;
  final bool english;

  /// The loudest the app plays (for small ears), 0.3 to 1.
  final double volume;

  /// The full version (all ten animals, 錄下來, 聽聽看); on while testing.
  final bool full;

  static const minuteChoices = [5, 10, 15, 20, 30];
  static const volumeChoices = [0.3, 0.5, 0.7, 0.85, 1.0];

  /// Whether [t] shows on the stage, and whether it opens.
  bool shows(Toy t) => !off.contains(t);
  bool opens(Toy t) => shows(t) && (full || t.free);

  Settings copyWith({Level? level, int? minutes, Set<Toy>? off, bool? music, bool? sounds, bool? voice, bool? english, double? volume, bool? full}) => Settings(
        level: level ?? this.level,
        minutes: minutes ?? this.minutes,
        off: off ?? this.off,
        music: music ?? this.music,
        sounds: sounds ?? this.sounds,
        voice: voice ?? this.voice,
        english: english ?? this.english,
        volume: volume ?? this.volume,
        full: full ?? this.full,
      );

  Map<String, dynamic> toJson() => {
        'level': level.name,
        'minutes': minutes,
        'off': [for (final t in off) t.name],
        'music': music,
        'sounds': sounds,
        'voice': voice,
        'english': english,
        'volume': volume,
        'full': full,
      };

  factory Settings.fromJson(Map<String, dynamic> j) {
    final m = j['minutes'], off = j['off'], v = j['volume'];
    bool flag(String k, bool d) => j[k] is bool ? j[k] as bool : d;
    return Settings(
      level: Level.values.asNameMap()[j['level']] ?? Level.small,
      minutes: m is int && minuteChoices.contains(m) ? m : 15,
      off: {
        if (off is List)
          for (final n in off) ?Toy.values.asNameMap()[n],
      },
      music: flag('music', true),
      sounds: flag('sounds', true),
      voice: flag('voice', true),
      english: flag('english', false),
      volume: v is num && v >= 0.3 && v <= 1 ? v.toDouble() : 0.7,
      full: flag('full', true),
    );
  }
}

/// A little song the child recorded (錄下來): the keys hit, cell by cell, on
/// one instrument. Kept on the phone only.
class Song {
  const Song({required this.instrument, required this.notes, required this.colour, required this.made});

  final Instrument instrument;

  /// One entry per cell: the key, or null for a rest.
  final List<int?> notes;

  /// Which of the eight tape colours.
  final int colour;
  final DateTime made;

  static const maxCells = 16;

  int get count => notes.where((n) => n != null).length;

  Map<String, dynamic> toJson() => {
        'instrument': instrument.name,
        'notes': notes,
        'colour': colour,
        'made': made.toIso8601String(),
      };

  /// Null for anything that is not a sound song.
  static Song? fromJson(Object? j) {
    if (j is! Map) return null;
    final ins = Instrument.values.asNameMap()[j['instrument']];
    final notes = j['notes'], made = j['made'] is String ? DateTime.tryParse(j['made'] as String) : null;
    if (ins == null || notes is! List || notes.isEmpty || notes.length > maxCells || made == null) return null;
    final keys = <int?>[];
    for (final n in notes) {
      if (n == null) {
        keys.add(null);
      } else if (n is int && n >= 0 && n < ins.keys.length) {
        keys.add(n);
      } else {
        return null;
      }
    }
    final c = j['colour'];
    return Song(instrument: ins, notes: keys, colour: c is int && c >= 0 ? c % 8 : 0, made: made);
  }
}

/// What was played on one day (for the parent: how long, which toy most).
class Today {
  const Today({required this.day, this.seconds = 0, this.opens = const {}});

  /// yyyy-mm-dd.
  final String day;
  final int seconds;
  final Map<Toy, int> opens;

  static String key(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  Toy? get favourite {
    Toy? best;
    for (final e in opens.entries) {
      if (best == null || e.value > opens[best]!) best = e.key;
    }
    return best;
  }

  Map<String, dynamic> toJson() => {'day': day, 'seconds': seconds, 'opens': {for (final e in opens.entries) e.key.name: e.value}};

  static Today? fromJson(Object? j) {
    if (j is! Map || j['day'] is! String) return null;
    final o = j['opens'];
    return Today(
      day: j['day'] as String,
      seconds: j['seconds'] is int ? j['seconds'] as int : 0,
      opens: {
        if (o is Map)
          for (final e in o.entries)
            if (Toy.values.asNameMap()[e.key] case final t? when e.value is int) t: e.value as int,
      },
    );
  }
}

/// The sitting under way, kept so that closing the app and opening it
/// again soon goes on with the same play time (docs/design.md 「每次玩多久」):
/// how long it has been played, and when the app was last in sight.
class Sitting {
  const Sitting(this.played, this.seenAt);

  /// Seconds of play time used so far.
  final int played;
  final DateTime seenAt;

  /// Away (or closed) this long is a rest: the next sitting starts afresh.
  static const keep = Duration(minutes: 10);

  /// How much of the play time is used up when the app opens at [now]:
  /// back within [keep] it goes on (the time away does not count, and a
  /// clock moved back meanwhile gives nothing extra); later it starts again.
  Duration usedAt(DateTime now) => now.difference(seenAt) >= keep ? Duration.zero : Duration(seconds: played);

  Map<String, dynamic> toJson() => {'played': played, 'seenAt': seenAt.toIso8601String()};

  static Sitting? fromJson(dynamic j) {
    if (j is! Map) return null;
    final p = j['played'], at = j['seenAt'];
    final seen = at is String ? DateTime.tryParse(at) : null;
    if (p is! int || p < 0 || seen == null) return null;
    return Sitting(math.min(p, 24 * 3600), seen);
  }
}

/// The parent gate's lock after wrong answers (kept, so closing the app
/// does not open it): three wrong in a row lock it for a minute, the next
/// three for five, then fifteen; a right answer starts it all again.
class GateLock {
  const GateLock({this.misses = 0, this.lockouts = 0, this.lockedAt});

  /// Wrong answers since the last lock (or the last right answer).
  final int misses;

  /// Locks so far (each one longer).
  final int lockouts;
  final DateTime? lockedAt;

  static const missesToLock = 3;
  static const lengths = [Duration(minutes: 1), Duration(minutes: 5), Duration(minutes: 15)];

  /// How long the latest lock lasts.
  Duration get length => lengths[(lockouts - 1).clamp(0, lengths.length - 1)];

  /// How long is left of the lock at [now] (zero: open). A phone clock
  /// moved back before the lock counts as the lock just starting, so it
  /// never lasts longer than its length.
  Duration leftAt(DateTime now) {
    final at = lockedAt;
    if (at == null) return Duration.zero;
    final gone = now.difference(at);
    final left = length - (gone.isNegative ? Duration.zero : gone);
    return left.isNegative ? Duration.zero : left;
  }

  bool lockedNow(DateTime now) => leftAt(now) > Duration.zero;

  /// A wrong answer at [now].
  GateLock miss(DateTime now) {
    final m = misses + 1;
    if (m < missesToLock) return GateLock(misses: m, lockouts: lockouts, lockedAt: lockedAt);
    return GateLock(lockouts: lockouts + 1, lockedAt: now);
  }

  /// The clock was moved back before the lock: it starts at [now] instead.
  GateLock anchoredAt(DateTime now) {
    final at = lockedAt;
    return at != null && now.isBefore(at) ? GateLock(misses: misses, lockouts: lockouts, lockedAt: now) : this;
  }

  Map<String, dynamic> toJson() => {'misses': misses, 'lockouts': lockouts, if (lockedAt != null) 'lockedAt': lockedAt!.toIso8601String()};

  static GateLock fromJson(dynamic j) {
    if (j is! Map) return const GateLock();
    final m = j['misses'], l = j['lockouts'], at = j['lockedAt'];
    return GateLock(
      misses: m is int && m >= 0 && m < missesToLock ? m : 0,
      lockouts: l is int && l >= 0 ? math.min(l, 99) : 0,
      lockedAt: at is String ? DateTime.tryParse(at) : null,
    );
  }
}

/// Everything kept: the settings, the songs (newest first, at most 8), today,
/// and when the rest began. One small file (store.dart).
class Game {
  const Game({this.settings = const Settings(), this.songs = const [], this.today, this.restSince, this.sitting, this.gate = const GateLock()});

  final Settings settings;
  final List<Song> songs;
  final Today? today;
  final DateTime? restSince;

  /// The sitting under way (null: none saved yet).
  final Sitting? sitting;

  /// The parent gate's lock after wrong answers.
  final GateLock gate;

  static const maxSongs = 8;
  static const restLength = Duration(hours: 1);

  /// Within the hour after the rest began (a phone clock moved back to before
  /// it does not keep the child waiting).
  /// Whether the rest is still on at [now]. A phone clock moved back to
  /// before the rest began keeps it on (RestGuard then starts the hour
  /// again from then, so it does not last for ever either).
  bool resting(DateTime now) {
    final since = restSince;
    if (since == null) return false;
    return now.difference(since) < restLength;
  }

  Game copyWith({Settings? settings, List<Song>? songs, Today? today, DateTime? restSince, bool clearRest = false, Sitting? sitting, GateLock? gate}) => Game(
        settings: settings ?? this.settings,
        songs: songs ?? this.songs,
        today: today ?? this.today,
        restSince: clearRest ? null : (restSince ?? this.restSince),
        sitting: sitting ?? this.sitting,
        gate: gate ?? this.gate,
      );

  /// The play time ran out at [now]; the sitting is over.
  Game rest(DateTime now) => copyWith(restSince: now, sitting: Sitting(0, now));
  Game playOn() => copyWith(clearRest: true);

  /// A new song goes first; the oldest drops off past [maxSongs]. An empty one is not kept.
  Game keep(Song s) {
    if (s.count == 0) return this;
    return copyWith(songs: [s, ...songs].take(maxSongs).toList());
  }

  Game forget(int i) => i < 0 || i >= songs.length ? this : copyWith(songs: [...songs]..removeAt(i));

  /// The next tape colour (round the eight).
  int get nextColour => songs.isEmpty ? 0 : (songs.first.colour + 1) % 8;

  Today _today(DateTime now) {
    final k = Today.key(now);
    final t = today;
    return t != null && t.day == k ? t : Today(day: k);
  }

  Game opened(Toy toy, DateTime now) {
    final t = _today(now);
    return copyWith(today: Today(day: t.day, seconds: t.seconds, opens: {...t.opens, toy: (t.opens[toy] ?? 0) + 1}));
  }

  Game played(Duration d, DateTime now) {
    final t = _today(now);
    return copyWith(today: Today(day: t.day, seconds: t.seconds + d.inSeconds, opens: t.opens));
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'settings': settings.toJson(),
        'songs': [for (final s in songs) s.toJson()],
        if (today != null) 'today': today!.toJson(),
        if (restSince != null) 'restSince': restSince!.toIso8601String(),
        if (sitting != null) 'sitting': sitting!.toJson(),
        'gate': gate.toJson(),
      };

  /// Whatever the file holds, a game comes out (a broken part is left out).
  factory Game.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const Game();
    final s = j['settings'], songs = j['songs'], rest = j['restSince'];
    return Game(
      settings: s is Map<String, dynamic> ? Settings.fromJson(s) : const Settings(),
      songs: [
        if (songs is List)
          for (final x in songs) ?Song.fromJson(x),
      ].take(maxSongs).toList(),
      today: Today.fromJson(j['today']),
      restSince: rest is String ? DateTime.tryParse(rest) : null,
      sitting: Sitting.fromJson(j['sitting']),
      gate: GateLock.fromJson(j['gate']),
    );
  }
}
