import 'dart:math';

final _rng = Random.secure();
const _alphabet = '0123456789abcdefghijklmnopqrstuvwxyz';

/// A short unique id: time-ordered prefix (base 36 ms) plus 8 random characters. Collision-safe across devices.
String newId() {
  final t = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
  final r = List.generate(8, (_) => _alphabet[_rng.nextInt(_alphabet.length)]).join();
  return '$t$r';
}
