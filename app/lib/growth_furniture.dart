part of 'recipes.dart';

/// The blocks that Iris lists somewhere, to tell whether a block has a relative with a form.
final Set<String> _listed = <String>{..._whole, ..._fastened, ..._posts, ..._partly.keys, ..._resting.keys};

/// How a block of a piece is cut and turned.
class _Cut {
  final String form;

  /// How often it is turned clockwise by a quarter from looking to the front.
  final int quarters;
  final bool upper;
  const _Cut(this.form, this.quarters, {this.upper = false});

  /// The names that a relative of [name] can start with, those that keep the most of it first.
  static Iterable<String> _stems(String name) sync* {
    final List<String> words = name.split('_');
    for (int first = 0; first < words.length; first++) {
      for (int last = words.length; last > first; last--) {
        final String stem = words.sublist(first, last).join('_');
        yield stem;
        if (stem.endsWith('s')) yield stem.substring(0, stem.length - 1);
      }
    }
  }

  /// The endings that a form has, and the material it is made of when there is none of its own.
  static (List<String>, String?) _endings(String form) => switch (form) {
    'WALL' => (const <String>['_wall', '_fence'], null),
    'FENCE' => (const <String>['_fence', '_wall'], null),
    'PANE' => (const <String>['_pane', '_bars'], null),
    'BUTTON' || 'PRESSURE_PLATE' => (const <String>['_button'], 'stone'),
    'FENCE_GATE' || 'DOOR' || 'TRAPDOOR' => (<String>['_${form.toLowerCase()}'], 'oak'),
    _ => (<String>['_${form.toLowerCase()}'], null),
  };

  /// The relative of [block] with this form, or [block] itself.
  String _member(String block) {
    if (form == FurnitureBlock.form) return block;
    final String id = block.split('[').first, space = id.contains(':') ? id.split(':').first : 'minecraft';
    final (List<String> endings, String? common) = _endings(form);
    for (final String stem in <String>[..._stems(id.split(':').last), ?common]) {
      for (final String ending in endings) {
        if (!_listed.contains('$space:$stem$ending')) continue;
        // Every material with a button has a plate.
        return '$space:$stem${form == 'PRESSURE_PLATE' ? '_pressure_plate' : ending}';
      }
    }
    return block;
  }

  /// [block] in this shape. Stairs and beds have their back to the wall, and the rest looks away from it.
  /// A direction that [block] names itself counts with its front to the south.
  String of(String block) {
    final String cut = _member(block);
    final _Hung made = _Hung(cut);
    final bool backed = made.name.endsWith('_stairs') || made.name.endsWith('_bed');
    final bool turns = made.takes.contains('facing=south') && !made.states.containsKey('facing');
    return blockWithState(<String, dynamic>{
      'block': turnedBlock(cut, quarters),
      'data': <String, String>{
        if (turns) 'facing': _compassAt((backed ? 0 : 2) + quarters),
        if (made.name.endsWith('_bed')) 'part': 'head',
        if (upper) ...switch (made.name) {
          final String slab when slab.endsWith('_slab') => const <String, String>{'type': 'top'},
          final String door when door.endsWith('_door') => const <String, String>{'half': 'upper'},
          final String half when half.endsWith('_stairs') || half.endsWith('_trapdoor') => const <String, String>{'half': 'top'},
          _ => const <String, String>{},
        },
      },
    });
  }

  static String _compassAt(int quarters) => const <String>['north', 'east', 'south', 'west'][quarters % 4];
}
