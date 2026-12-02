// The data model of the thread. Pure Dart: no Flutter imports, so it is unit-tested directly.
// Field names follow the PWA (VighneshHarihar/Upanishadh/kalachakra), so a database exported there opens here.

/// The five sheaths of a person (TU 2.2–2.5).
enum Kosha {
  anna('Annamaya', 'Body', 'Food, sleep, movement, health', Sphere.outer),
  prana('Prāṇamaya', 'Energy', 'Breath, vitality, rhythm, routine', Sphere.outer),
  manas('Manomaya', 'Mind', 'Emotions, attention, relationships', Sphere.inner),
  vijnana('Vijñānamaya', 'Intellect', 'Learning, skill, work, discernment', Sphere.outer),
  ananda('Ānandamaya', 'Bliss', 'Meaning, meditation, service, creation', Sphere.inner);

  const Kosha(this.iast, this.en, this.domain, this.sphere);
  final String iast;
  final String en;
  final String domain;
  final Sphere sphere;

  static Kosha parse(String? s) => Kosha.values.firstWhere((k) => k.name == s, orElse: () => Kosha.prana);
}

/// Īśā 11: outer work in the world (avidyā) and inner knowing (vidyā).
enum Sphere {
  outer,
  inner;

  static Sphere parse(String? s) => s == 'inner' ? Sphere.inner : Sphere.outer;
}

/// The quality of an hour: good (śreyas), sustaining (sleep, food, chores) or pleasant (preyas). KaU 1.2.1, TU 3.7.
enum TimeQuality {
  shreyas('Good', 'builds the sheath, even if hard'),
  sustain('Sustaining', 'holds the chariot: sleep, food, chores'),
  preyas('Pleasant', 'pleasant now, costly later');

  const TimeQuality(this.en, this.desc);
  final String en;
  final String desc;

  static TimeQuality parse(String? s) => TimeQuality.values.firstWhere((q) => q.name == s, orElse: () => TimeQuality.sustain);
}

/// Lakṣya (MuU 2.2.4): a label of your own saying what an activity is for.
class Focus {
  const Focus({required this.id, required this.title, required this.color, required this.order, this.archived = false});
  final String id;
  final String title;

  /// ARGB colour value.
  final int color;
  final int order;
  final bool archived;

  Focus copyWith({String? title, int? color, int? order, bool? archived}) =>
      Focus(id: id, title: title ?? this.title, color: color ?? this.color, order: order ?? this.order, archived: archived ?? this.archived);

  @override
  bool operator ==(Object other) =>
      other is Focus && other.id == id && other.title == title && other.color == color && other.order == order && other.archived == archived;
  @override
  int get hashCode => Object.hash(id, title, color, order, archived);
}

/// Kriyā: anything the hours of a day go to.
class Activity {
  const Activity({
    required this.id,
    required this.title,
    required this.kosha,
    required this.quality,
    required this.order,
    Sphere? sphere,
    this.minutes = 0,
    this.rest = false,
    this.focusId,
    this.archived = false,
  }) : sphere = sphere ?? (kosha == Kosha.manas || kosha == Kosha.ananda ? Sphere.inner : Sphere.outer);

  final String id;
  final String title;
  final Kosha kosha;
  final Sphere sphere;
  final TimeQuality quality;

  /// Its measure in minutes (0 = none): progress and the alert while it runs.
  final int minutes;

  /// Counts as the night's sleep (ChU 6.8.1).
  final bool rest;
  final String? focusId;
  final int order;
  final bool archived;

  Activity copyWith({
    String? title,
    Kosha? kosha,
    Sphere? sphere,
    TimeQuality? quality,
    int? minutes,
    bool? rest,
    String? Function()? focusId,
    int? order,
    bool? archived,
  }) => Activity(
    id: id,
    title: title ?? this.title,
    kosha: kosha ?? this.kosha,
    sphere: sphere ?? (kosha != null ? null : this.sphere),
    quality: quality ?? this.quality,
    minutes: minutes ?? this.minutes,
    rest: rest ?? this.rest,
    focusId: focusId != null ? focusId() : this.focusId,
    order: order ?? this.order,
    archived: archived ?? this.archived,
  );

  @override
  bool operator ==(Object other) =>
      other is Activity &&
      other.id == id &&
      other.title == title &&
      other.kosha == kosha &&
      other.sphere == sphere &&
      other.quality == quality &&
      other.minutes == minutes &&
      other.rest == rest &&
      other.focusId == focusId &&
      other.order == order &&
      other.archived == archived;
  @override
  int get hashCode => Object.hash(id, title, kosha, sphere, quality, minutes, rest, focusId, order, archived);
}

/// What a span records about the thing being done: a snapshot, so later renames never rewrite history.
class Snap {
  const Snap({
    required this.title,
    required this.kosha,
    required this.sphere,
    required this.quality,
    this.activityId,
    this.vowId,
    this.intentionId,
    this.target,
    this.rest = false,
    this.focusId,
    this.focus,
  });

  final String title;
  final Kosha kosha;
  final Sphere sphere;
  final TimeQuality quality;
  final String? activityId;
  final String? vowId;
  final String? intentionId;
  final int? target;
  final bool rest;
  final String? focusId;
  final String? focus;

  factory Snap.ofActivity(Activity a, [List<Focus> focuses = const []]) {
    Focus? f;
    for (final x in focuses) {
      if (x.id == a.focusId) f = x;
    }
    return Snap(
      title: a.title,
      kosha: a.kosha,
      sphere: a.sphere,
      quality: a.quality,
      activityId: a.id,
      target: a.minutes > 0 ? a.minutes : null,
      rest: a.rest,
      focusId: f?.id,
      focus: f?.title,
    );
  }

  /// Something typed in, not (yet) an activity.
  factory Snap.adHoc(String title, {Kosha kosha = Kosha.prana, TimeQuality quality = TimeQuality.sustain}) =>
      Snap(title: title, kosha: kosha, sphere: kosha.sphere, quality: quality);
}

/// A span of the thread (sūtra, BU 3.7.2): one stretch of continuous time on one thing. Spans never overlap; only the
/// last may still be open (end == null).
class Span {
  const Span({
    required this.id,
    required this.start,
    required this.end,
    required this.title,
    required this.kosha,
    required this.sphere,
    required this.quality,
    this.activityId,
    this.vowId,
    this.intentionId,
    this.target,
    this.rest = false,
    this.focusId,
    this.focus,
    this.notes,
    this.vidya = false,
    this.shraddha = false,
    this.upanishad = false,
  });

  factory Span.of(String id, int start, int? end, Snap s) => Span(
    id: id,
    start: start,
    end: end,
    title: s.title,
    kosha: s.kosha,
    sphere: s.sphere,
    quality: s.quality,
    activityId: s.activityId,
    vowId: s.vowId,
    intentionId: s.intentionId,
    target: s.target,
    rest: s.rest,
    focusId: s.focusId,
    focus: s.focus,
  );

  final String id;

  /// ms since 1970 (UTC instant).
  final int start;

  /// null while it is the one thing being done now.
  final int? end;
  final String title;
  final Kosha kosha;
  final Sphere sphere;
  final TimeQuality quality;
  final String? activityId;
  final String? vowId;
  final String? intentionId;
  final int? target;
  final bool rest;
  final String? focusId;
  final String? focus;
  final String? notes;
  final bool vidya;
  final bool shraddha;
  final bool upanishad;

  bool get isOpen => end == null;
  Snap get snap => Snap(
    title: title,
    kosha: kosha,
    sphere: sphere,
    quality: quality,
    activityId: activityId,
    vowId: vowId,
    intentionId: intentionId,
    target: target,
    rest: rest,
    focusId: focusId,
    focus: focus,
  );

  int endOr(int now) => end ?? (now > start ? now : start);
  Duration elapsed(int now) => Duration(milliseconds: endOr(now) - start);

  /// Sentinel for nullable fields in [copyWith].
  static const _keep = Object();

  Span copyWith({String? id, int? start, Object? end = _keep, Object? notes = _keep, bool? vidya, bool? shraddha, bool? upanishad}) => Span(
    id: id ?? this.id,
    start: start ?? this.start,
    end: identical(end, _keep) ? this.end : end as int?,
    title: title,
    kosha: kosha,
    sphere: sphere,
    quality: quality,
    activityId: activityId,
    vowId: vowId,
    intentionId: intentionId,
    target: target,
    rest: rest,
    focusId: focusId,
    focus: focus,
    notes: identical(notes, _keep) ? this.notes : notes as String?,
    vidya: vidya ?? this.vidya,
    shraddha: shraddha ?? this.shraddha,
    upanishad: upanishad ?? this.upanishad,
  );

  /// The same times, notes and multipliers; a new snapshot.
  Span withSnap(Snap s, {bool keepNotes = true}) => Span(
    id: id,
    start: start,
    end: end,
    title: s.title,
    kosha: s.kosha,
    sphere: s.sphere,
    quality: s.quality,
    activityId: s.activityId,
    vowId: s.vowId,
    intentionId: s.intentionId,
    target: s.target,
    rest: s.rest,
    focusId: s.focusId,
    focus: s.focus,
    notes: keepNotes ? notes : null,
    vidya: vidya,
    shraddha: shraddha,
    upanishad: upanishad,
  );

  @override
  bool operator ==(Object other) =>
      other is Span &&
      other.id == id &&
      other.start == start &&
      other.end == end &&
      other.title == title &&
      other.kosha == kosha &&
      other.sphere == sphere &&
      other.quality == quality &&
      other.activityId == activityId &&
      other.vowId == vowId &&
      other.intentionId == intentionId &&
      other.target == target &&
      other.rest == rest &&
      other.focusId == focusId &&
      other.focus == focus &&
      other.notes == notes &&
      other.vidya == vidya &&
      other.shraddha == shraddha &&
      other.upanishad == upanishad;

  @override
  int get hashCode => Object.hashAll([
    id,
    start,
    end,
    title,
    kosha,
    sphere,
    quality,
    activityId,
    vowId,
    intentionId,
    target,
    rest,
    focusId,
    focus,
    notes,
    vidya,
    shraddha,
    upanishad,
  ]);

  @override
  String toString() => 'Span($id, $title, $start → $end)';
}

/// Everything the thread screens need, loaded and saved as one.
class ThreadState {
  const ThreadState({required this.activities, required this.focuses, required this.spans});
  static const empty = ThreadState(activities: [], focuses: [], spans: []);

  final List<Activity> activities;
  final List<Focus> focuses;

  /// Ordered by start; a valid thread (see thread.dart).
  final List<Span> spans;

  Span? get active => spans.isNotEmpty && spans.last.isOpen ? spans.last : null;

  List<Activity> get liveActivities => [...activities.where((a) => !a.archived)]..sort((a, b) => a.order.compareTo(b.order));
  List<Focus> get liveFocuses => [...focuses.where((f) => !f.archived)]..sort((a, b) => a.order.compareTo(b.order));

  Activity? activity(String? id) {
    if (id == null) return null;
    for (final a in activities) {
      if (a.id == id) return a;
    }
    return null;
  }

  Focus? focus(String? id) {
    if (id == null) return null;
    for (final f in focuses) {
      if (f.id == id) return f;
    }
    return null;
  }

  ThreadState copyWith({List<Activity>? activities, List<Focus>? focuses, List<Span>? spans}) =>
      ThreadState(activities: activities ?? this.activities, focuses: focuses ?? this.focuses, spans: spans ?? this.spans);
}
