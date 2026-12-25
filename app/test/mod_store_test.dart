import 'package:iris_studio/mod_store.dart';
import 'package:test/test.dart';

import 'mod_checks.dart';

void main() {
  test('mods in memory', () => checkModStore(MemoryMods()));
}
