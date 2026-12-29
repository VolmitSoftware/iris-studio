import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/mod_store.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:iris_studio/zip.dart';
import 'package:iris_studio_desktop/assets.dart';
import 'package:iris_studio_desktop/datapack_folder.dart';
import 'package:iris_studio_desktop/mod_folder.dart';

import '../../app/test/mod_checks.dart';

final class _FullDisk extends IOOverrides {
  @override
  File createFile(String path) => _FullFile(super.createFile(path));
}

class _FullFile implements File {
  final File file;
  _FullFile(this.file);
  @override
  Future<File> writeAsBytes(List<int> bytes, {FileMode mode = FileMode.write, bool flush = false}) async {
    await file.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
    throw FileSystemException('Write failed', 'mod', OSError('No space left on device', Platform.isWindows ? 112 : 28));
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) => file.delete();
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('${invocation.memberName}');
}

void main() {
  test('the land of the game is asked for again until Mojang has sent it', () {
    final Map<String, Uint8List> packed = repositoryBundle('..', 'land');
    final VanillaLand offline = VanillaLand.offline(packed);
    expect(DesktopAssets.hasLand(offline), isFalse);
    final VanillaLand whole = VanillaLand(<String, Uint8List>{...offline.files, 'data/minecraft/worldgen/biome/plains.json': Uint8List(2)});
    expect(DesktopAssets.hasLand(whole), isTrue);
  });

  late Directory temp;
  setUp(() async => temp = await Directory.systemTemp.createTemp('mods-'));
  tearDown(() => temp.delete(recursive: true));

  test('mods in folders', () => checkModStore(ModFolder(temp)));

  test('a full disk keeps the mod that was there', () async {
    final ModFolder store = ModFolder(temp);
    await store.keep('pack-1', StoredMod('create', Uint8List(9), 'old'));
    await IOOverrides.runWithIOOverrides(() async {
      expect(await store.keep('pack-1', StoredMod('create', Uint8List(5000), 'new')), isFalse);
    }, _FullDisk());
    expect((await store.load('pack-1')).single.server, 'old');
    expect(Directory('${temp.path}/pack-1').listSync(), hasLength(1));
  });

  test('a mod never leaves its folder', () {
    final ModFolder store = ModFolder(temp);
    expect(() => store.load('../pack-1'), throwsArgumentError);
    expect(store.drop('pack-1', '../create'), throwsArgumentError);
  });

  test('a cut file reads as an empty archive', () async {
    await Directory('${temp.path}/pack-1').create();
    await File('${temp.path}/pack-1/create.mod').writeAsBytes(<int>[9, 9]);
    expect((await ModFolder(temp).load('pack-1')).single.archive, isEmpty);
  });

  test('a folder with a datapack becomes a ZIP', () async {
    expect(await packDatapack(temp.path), isNull);
    await File('${temp.path}/pack.mcmeta').writeAsString('{}');
    await File('${temp.path}/data/a/worldgen/biome/b.json').create(recursive: true);
    await File('${temp.path}/.git/config').create(recursive: true);
    expect(unzip((await packDatapack(temp.path))!).keys, unorderedEquals(<String>['pack.mcmeta', 'data/a/worldgen/biome/b.json']));
  });
}
