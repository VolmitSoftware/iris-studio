import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/land_source.dart';
import 'package:test/test.dart';

void main() {
  const String hills = 'land/hills/world.land', isles = 'land/sky/isles.land';
  late Map<String, String> there;
  late List<String> made;
  late PreviewLands lands;

  setUp(() {
    there = <String, String>{hills: 'one'};
    made = <String>[];
    lands = PreviewLands((String file) async {
      made.add(file);
      return switch (there[file]) { final String text => Uint8List.fromList(utf8.encode(text)), null => null };
    });
  });

  test('previews share the land of a dimension, and nothing follows a change before one asked', () async {
    expect(lands.used, isFalse);
    expect(await lands.renew(), isFalse);
    expect(made, isEmpty);
    final Uint8List? land = await lands.file(hills);
    expect(await lands.file(hills), same(land));
    expect(made, <String>[hills]);
    expect(lands.used, isTrue);
  });

  test('only other land asks for new previews', () async {
    await lands.file(hills);
    expect(await lands.renew(), isFalse);
    there[hills] = 'two';
    expect(await lands.renew(), isTrue);
    expect(await lands.file(hills), utf8.encode('two'));
    expect(await lands.renew(), isFalse);
    there.clear();
    expect(await lands.renew(), isTrue);
    expect(await lands.file(hills), isNull);
  });

  test('land that was not there is noticed when it comes', () async {
    expect(await lands.file(isles), isNull);
    expect(await lands.renew(), isFalse);
    there[isles] = 'isles';
    expect(await lands.renew(), isTrue);
  });

  test('a failure is no land and is not kept', () async {
    bool broken = true;
    final PreviewLands server = PreviewLands((String file) async => broken ? throw StateError('No connection') : Uint8List(3));
    await expectLater(server.file(hills), throwsStateError);
    expect(await server.renew(), isFalse);
    broken = false;
    expect(await server.renew(), isTrue);
    expect(await server.file(hills), Uint8List(3));
  });

  test('the land of a server that is gone does not come back late', () async {
    final List<Completer<Uint8List?>> answers = <Completer<Uint8List?>>[];
    final PreviewLands slow = PreviewLands((String file) => (answers..add(Completer<Uint8List?>())).last.future);
    final Future<Uint8List?> early = slow.file(hills);
    final Future<bool> renewed = slow.renew();
    answers[0].complete(Uint8List(1));
    await early;
    final Future<Uint8List?> late = slow.file(hills);
    answers[1].complete(Uint8List(2));
    expect(await late, Uint8List(2));
    expect(await renewed, isTrue);
  });
}
