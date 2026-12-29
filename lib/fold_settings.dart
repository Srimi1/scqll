import 'dart:math';
import 'dart:ui';

/// Each paired item is immediately followed by its partner. The cover, when
/// pinned, is first and occupies its own slide.
class FoldSettings {
  final List<String> order;
  final Set<String> pairs;
  final bool locked;
  final String layout;
  final Map<String, Rect> focus;

  /// Calendar months explicitly assigned to photos in Year recap.
  final Map<String, DateTime> recapDates;
  final int seed;
  final double gap;
  FoldSettings({
    required List<String> order,
    Set<String> pairs = const {},
    this.layout = 'auto',
    this.locked = false,
    Map<String, Rect> focus = const {},
    Map<String, DateTime> recapDates = const {},
    this.seed = 0,
    this.gap = 12,
  }) : order = List.unmodifiable(order),
       pairs = Set.unmodifiable(pairs),
       focus = Map.unmodifiable(focus),
       recapDates = Map.unmodifiable({
         for (final id in order)
           if (recapDates[id] case final date?)
             id: DateTime(date.year, date.month),
       }) {
    if (order.length < 2 ||
        order.length > 30 ||
        order.toSet().length != order.length ||
        pairs.any((id) {
          final i = order.indexOf(id);
          return i < 0 ||
              i == order.length - 1 ||
              pairs.contains(order[i + 1]) ||
              (locked && i == 0);
        }) ||
        !gap.isFinite ||
        gap < 0 ||
        gap > 60 ||
        focus.entries.any(
          (e) =>
              !order.contains(e.key) ||
              !e.value.isFinite ||
              e.value.isEmpty ||
              e.value.left < 0 ||
              e.value.top < 0 ||
              e.value.right > 1 ||
              e.value.bottom > 1,
        )) {
      throw const FormatException('Invalid photo layout');
    }
  }
  FoldSettings edit({
    List<String>? order,
    Set<String>? pairs,
    String? layout,
    bool? locked,
    Map<String, Rect>? focus,
    Map<String, DateTime>? recapDates,
    int? seed,
    double? gap,
  }) => FoldSettings(
    order: order ?? this.order,
    pairs: pairs ?? this.pairs,
    layout: layout ?? this.layout,
    locked: locked ?? this.locked,
    focus: focus ?? this.focus,
    recapDates: recapDates ?? this.recapDates,
    seed: seed ?? this.seed,
    gap: gap ?? this.gap,
  );
  String? get cover => locked ? order.first : null;
  String? partner(String id) {
    final i = order.indexOf(id);
    if (pairs.contains(id)) return order[i + 1];
    return i > 0 && pairs.contains(order[i - 1]) ? order[i - 1] : null;
  }

  FoldSettings pin(String id) {
    if (id == cover) return edit(locked: false);
    if (partner(id) != null || !order.contains(id)) {
      throw ArgumentError('Unpair first');
    }
    return edit(order: [id, ...order.where((e) => e != id)], locked: true);
  }

  FoldSettings unpair(String id) =>
      edit(pairs: {...pairs}..removeAll([id, partner(id)]));
  FoldSettings pair(String first, String second) {
    if (first == second ||
        [
          first,
          second,
        ].any((p) => p == cover || partner(p) != null || !order.contains(p))) {
      throw ArgumentError('Choose two available photos');
    }
    final next = order.toList()..remove(second);
    next.insert(next.indexOf(first) + 1, second);
    return edit(order: next, pairs: {...pairs, first});
  }

  List<List<String>> get groups => [
    for (int i = 0; i < order.length; i++)
      if (i == 0 || !pairs.contains(order[i - 1]))
        [order[i], if (pairs.contains(order[i])) order[i + 1]],
  ];
  FoldSettings shuffle() {
    final movable = groups.skip(locked ? 1 : 0).toList();
    final first = movable.first;
    movable.shuffle(Random(seed + 1));
    if (movable.length > 1 && movable.first == first) {
      movable.add(movable.removeAt(0));
    }
    return edit(
      order: [if (locked) order.first, ...movable.expand((g) => g)],
      seed: seed + 1,
    );
  }

  Map<String, dynamic> toJson() => {
    'order': order,
    'pairs': pairs.toList(),
    if (layout != 'auto') 'layout': layout,
    'locked': locked,
    'seed': seed,
    'gap': gap,
    'focus': {
      for (final e in focus.entries)
        e.key: [e.value.left, e.value.top, e.value.right, e.value.bottom],
    },
    if (recapDates.isNotEmpty)
      'recapDates': {
        for (final e in recapDates.entries)
          e.key: [e.value.year, e.value.month],
      },
  };
  factory FoldSettings.fromJson(Map<String, dynamic> json) {
    final focus = <String, Rect>{};
    for (final entry in (json['focus'] as Map).entries) {
      final v = (entry.value as List).cast<num>();
      focus[entry.key] = Rect.fromLTRB(
        v[0].toDouble(),
        v[1].toDouble(),
        v[2].toDouble(),
        v[3].toDouble(),
      );
    }
    final recapDates = <String, DateTime>{};
    if (json['recapDates'] case final Map values) {
      for (final entry in values.entries) {
        if (entry case MapEntry(key: String id, value: [int year, int month])) {
          if (year >= 1900 && year <= 9999 && month >= 1 && month <= 12) {
            recapDates[id] = DateTime(year, month);
          }
        }
      }
    }
    return FoldSettings(
      order: (json['order'] as List).cast<String>(),
      pairs: (json['pairs'] as List).cast<String>().toSet(),
      layout: ['strip', 'editorial'].contains(json['layout'])
          ? json['layout']
          : 'auto',
      locked: json['locked'],
      seed: json['seed'],
      focus: focus,
      recapDates: recapDates,
      gap: (json['gap'] as num).toDouble(),
    );
  }
}

/// A break is legal unless it splits a pair or adds to a pinned cover.
Iterable<int> groupEnds(FoldSettings rules, int start) sync* {
  final n = rules.order.length;
  for (int end = start + 1; end <= n && end <= start + 3; end++) {
    if (start == 0 && rules.locked && end > 1) break;
    if (!rules.pairs.contains(rules.order[end - 1])) yield end;
  }
}

List<int> lengths(FoldSettings rules) {
  final counts = List.generate(rules.order.length + 1, (_) => <int>{});
  counts.first.add(0);
  for (int i = 0; i < rules.order.length; i++) {
    for (final end in groupEnds(rules, i)) {
      counts[end].addAll(counts[i].where((c) => c < 20).map((c) => c + 1));
    }
  }
  return counts.last.toList()..sort();
}
