import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/drawings.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

void main() {
  Json layer(List<String> rows, [Json rest = const <String, dynamic>{}]) => <String, dynamic>{'rows': rows, ...rest};
  Json symbol(String symbol, [Json rest = const <String, dynamic>{}]) => <String, dynamic>{'symbol': symbol, ...rest};
  Json house() => <String, dynamic>{
    'legend': <Json>[
      symbol('#', <String, dynamic>{'role': 'wall'}),
      symbol('^>v<', <String, dynamic>{'role': 'roof', 'form': 'STAIRS'}),
      symbol('.', <String, dynamic>{'clear': true}),
    ],
    'layers': <Json>[
      layer(<String>['###', '#.#', '###'], <String, dynamic>{'height': 3}),
      layer(<String>['v', '^'], <String, dynamic>{'right': 1, 'out': 1}),
    ],
  };
  List<Object?> rows(Json data, int layer) => ((data['layers'] as List<dynamic>)[layer] as Json)['rows'] as List<Object?>;

  test('a drawing is as large as its layers together', () {
    final Drawing drawing = Drawing(house());
    expect((drawing.width, drawing.depth, drawing.height), (3, 3, 4));
    expect(drawing.layers.map((DrawnLayer layer) => layer.up), <int>[0, 3]);
    expect(<String>[drawing.at(1, 1, 1), drawing.at(1, 1, 2), drawing.at(1, 0, 1), drawing.at(1, 2, 2), drawing.at(0, 1, 1)], <String>['v', '^', ' ', ' ', '.']);
    expect(drawing.inks['<']!.quarters, 3);
    final Drawing empty = Drawing(<String, dynamic>{});
    expect((empty.width, empty.depth, empty.height, empty.legend.length), (0, 0, 0, 0));
  });

  test('a character without a symbol is known', () {
    final Json data = house();
    expect(Drawing(data).strangers, isEmpty);
    (data['legend'] as List<dynamic>).removeLast();
    expect(Drawing(data).strangers, <String>{'.'});
  });

  test('a character is written where the layer starts later, and rows never get shorter', () {
    final Json data = house();
    Drawing(data).write(1, <(int, int)>[(0, 0), (2, 1)], '#');
    expect(rows(data, 1), <String>['#', ' v#', ' ^']);
    expect((data['layers'] as List<dynamic>)[1], isNot(anyOf(contains('right'), contains('out'))));
    Drawing(data).write(0, <(int, int)>[(2, 0), (2, 1), (2, 2)], Drawing.blank);
    expect(rows(data, 0), <String>['## ', '#. ', '## ']);
    expect(Drawing(data).width, 3);
  });

  test('a stroke beside the drawing makes it larger without moving the other layers', () {
    final Json data = house();
    final String second = Drawing(data).at(1, 1, 1);
    Drawing(data).write(0, <(int, int)>[(-1, 0), (0, -1), (3, 2)], '#');
    final Drawing grown = Drawing(data);
    expect((grown.width, grown.depth), (5, 4));
    expect(rows(data, 0), <String>[' #', '####', ' #.#', ' ####']);
    expect(grown.at(1, 2, 2), second);
    // Nothing is written two blocks away, and erasing beside it does not make it larger.
    Drawing(data).write(0, <(int, int)>[(9, 9)], '#');
    Drawing(data).write(0, <(int, int)>[(5, 0)], Drawing.blank);
    expect((Drawing(data).width, Drawing(data).depth), (5, 4));
  });

  test('an empty layer starts with the first character', () {
    final Json data = house();
    Drawing(data).addLayer(1);
    Drawing(data).write(1, <(int, int)>[(2, 1)], '#');
    expect((data['layers'] as List<dynamic>)[1], layer(<String>['#'], <String, dynamic>{'right': 2, 'out': 1}));
    expect(Drawing(data).width, 3);
  });

  test('a drawing ends at the size that Iris takes', () {
    final Json data = <String, dynamic>{
      'legend': <Json>[symbol('#')],
      'layers': <Json>[
        layer(<String>['#' * PackLimits.MAX_DRAWING_SIZE]),
      ],
    };
    expect(Drawing(data).takes(PackLimits.MAX_DRAWING_SIZE, 0), isFalse);
    expect(Drawing(data).takes(-1, 0), isFalse);
    expect(Drawing(data).takes(0, 1), isTrue);
  });

  test('a symbol takes its characters in every row with it', () {
    final Json data = house();
    Drawing(data).rename(1, 'nesw');
    expect(rows(data, 1), <String>['s', 'n']);
    Drawing(data).rename(1, 'S');
    expect(rows(data, 1), <String>['S', 'S']);
    for (final String wrong in <String>['', 'ab', 'a b ', 'aabb', '#']) {
      expect(() => Drawing(data).rename(1, wrong), throwsStateError, reason: wrong);
    }
    Drawing(data).rename(0, null);
    expect(rows(data, 0), <String>['   ', ' . ', '   ']);
    expect(Drawing(data).legend, hasLength(2));
    Drawing(data).addSymbol(Drawing(data).unused);
    expect(Drawing(data).inks.keys, hasLength(3));
  });

  test('the picture shows every cell with the color of its block, and stairs with their low side', () {
    final Drawing drawing = Drawing(house());
    const int wall = 0xff102030, roof = 0xff90a0b0;
    const Map<String, int> colors = <String, int>{'#': wall, '^': roof, 'v': roof, '<': roof, '>': roof};
    DrawingPicture picture(int layer) => DrawingPicture(drawing, layer, 10);
    final DrawingPicture ground = picture(0);
    expect((ground.width, ground.height), (51, 51));
    expect(ground.spot(15, 25), (0, 1));
    expect(ground.spot(3, 49), (-1, 3));
    int at(Pixels image, int x, int y) => image.rgba[y * image.width + x];
    final Pixels walls = ground.draw(colors, dark: true);
    expect(at(walls, 15, 15), wall);
    expect(at(walls, 5, 5), isNot(wall));
    expect(at(ground.draw(colors, dark: true, over: <(int, int), String>{(-1, -1): '#'}), 5, 5), wall);
    final Pixels stairs = picture(1).draw(colors, dark: false);
    // The tall side of v is in front, that of ^ behind.
    expect(at(stairs, 25, 28), roof);
    expect(at(stairs, 25, 22), isNot(roof));
    expect(at(stairs, 25, 32), roof);
    expect(at(stairs, 25, 38), isNot(roof));
  });
}
