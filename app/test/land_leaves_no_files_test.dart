import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/export_files.dart';
import 'package:iris_studio/folder_sync.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/land_source.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/revisions.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'folder_fake.dart';
import 'smooth_iris.dart';

/// The land of a preview belongs to Minecraft or to the author of a datapack, and packs are published.
void main() {
  late Pack before;
  late History history;

  setUp(() async {
    final Pack plain = (Creation(Foundation.overworld)
          ..key = 'hills'
          ..name = 'Hills')
        .build();
    final String region = plain.files.keys.firstWhere((String path) => path.startsWith('regions/'));
    before = plain.write(region, <String, dynamic>{'name': 'Borrowed', 'land': <String, dynamic>{'dimension': 'minecraft:overworld'}});
    int drawn = 0;
    final PreviewLands lands = PreviewLands((String file) async => landFile(<String>['minecraft:plains', if (drawn > 0) 'minecraft:desert']));
    final LocalSketches sketches = smoothSketches()..lands = lands.file;
    Future<WorldMap> draw(Pack pack) => sketches.map(pack, 7, const MapRequest('BIOME', size: 64, scale: 8, x: 0, z: 0)).result;
    bool shows(WorldMap map, String biome) => map.subjects.values.any((MapSubject subject) => subject.path == 'biomes/$biome.json');
    final WorldMap first = await draw(before);
    expect(shows(first, 'minecraft:plains'), isTrue);
    drawn++;
    expect(await lands.renew(), isTrue);
    history = History(before).reland(1).$1;
    expect(shows(await draw(history.current), 'minecraft:desert'), isTrue);
  });

  void expectOwnFiles(Iterable<String> paths) => expect(paths, unorderedEquals(before.files.keys));

  test('a draft holds only the files of the pack', () async {
    final MemoryDrafts store = MemoryDrafts();
    final DraftWriter writer = DraftWriter(store);
    await writer.save(history, RevisionJournal(), 'Hills');
    expectOwnFiles((await store.load(writer.id))!.pack.files.keys);
  });

  test('a folder gets no land', () {
    final FolderSync sync = FolderSync(FakeFolder(before.files), base: before.files, disk: before.files);
    expect(sync.plan(RevisionJournal(), history.current).outgoing, isEmpty);
    final Pack edited = history.current.write(before.dimension, <String, dynamic>{...before.read(before.dimension), 'name': 'Other'});
    expect(sync.plan(RevisionJournal(), edited).outgoing.keys, <String>[before.dimension]);
  });

  test('an export holds only the files of the pack', () async {
    expectOwnFiles(Pack.unzip(history.current.zip()).files.keys);
    final ResourceIndex index = PackInspector(Schemas(repositoryBundle('..', 'iris/editor'))).index(history.current);
    expectOwnFiles((await exportFiles(index, const ExportOptions())).files.keys);
  });
}
