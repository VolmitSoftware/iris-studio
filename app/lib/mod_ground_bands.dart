/// The coloured layers of badlands.
library;

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'mod_ground_noise.dart';

/// The bands of Minecraft from one block to the next, drawn as it draws them. It repeats them.
/// Every world has others there. With this seed each colour is about as frequent as in the mean of many worlds.
List<String> terracottaBands() {
  final Rolls rolls = Rolls(278);
  final List<String> bands = List<String>.filled(192, 'minecraft:terracotta');
  int between(int least, int most) => least + rolls.below(most - least + 1);
  void lay(int width, String color) {
    for (int left = between(6, 15); left > 0; left--) {
      final int wide = width + rolls.below(3), start = rolls.below(bands.length);
      bands.fillRange(start, (start + wide).clamp(0, bands.length), 'minecraft:$color');
    }
  }

  for (int i = between(1, 5); i < bands.length; i += between(2, 6)) {
    bands[i] = 'minecraft:orange_terracotta';
  }
  lay(1, 'yellow_terracotta');
  lay(2, 'brown_terracotta');
  lay(1, 'red_terracotta');
  int start = 0;
  for (int left = between(9, 15); left > 0 && start < bands.length; left--, start += between(4, 19)) {
    bands[start] = 'minecraft:white_terracotta';
    if (start > 1 && rolls.next() < .5) bands[start - 1] = 'minecraft:light_gray_terracotta';
    if (start + 1 < bands.length && rolls.next() < .5) bands[start + 1] = 'minecraft:light_gray_terracotta';
  }
  return bands;
}

/// The bands as a palette. The weight of a block is how many blocks its band is high.
List<Json> bandPalette() {
  final List<Json> palette = <Json>[];
  String? last;
  for (final String band in terracottaBands()) {
    if (band == last) {
      palette.last['weight'] = (palette.last['weight'] as int? ?? IrisBlockData.weight) + 1;
    } else {
      palette.add(<String, dynamic>{'block': last = band});
    }
  }
  return palette;
}
