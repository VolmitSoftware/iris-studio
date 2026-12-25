/// Everything that builds a shape, by the type that Minecraft gives it.
library;

import 'mod_shape_bodies.dart';
import 'mod_shape_caves.dart';
import 'mod_shape_columns.dart';
import 'mod_shape_coral.dart';
import 'mod_shape_crevasse.dart';
import 'mod_shape_ice.dart';
import 'mod_shape_ore.dart';
import 'mod_shape_run.dart';
import 'mod_shape_sculk.dart';
import 'mod_shape_templates.dart';

final Map<String, ShapeFeature> shapeFeatures = <String, ShapeFeature>{
  ...gatheringFeatures, ...bodyFeatures, ...iceFeatures, ...columnFeatures, ...caveFeatures, ...sculkFeatures, ...templateFeatures,
  ...coralFeatures, ...oreFeatures, 'crevasse': buildCrevasse,
};
