import 'package:iris_studio/atlas.dart' show Json;

/// How far an object that stands alone on a site may reach from its middle, as Iris plans it:
/// eight blocks of softened ground and a small edge stay free.
int roomIn(Json structure) => (structure['maxSizeChunks'] as int) * 16 - 8 - 5;
