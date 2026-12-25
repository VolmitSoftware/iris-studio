import 'atlas.dart' show Json;
import 'preview.dart';

/// Which blocks to sketch: the ground of a biome with what stands on it, or a cut through layers alone.
class BlockRequest {
  final Json? biome;
  final List<dynamic> layers;

  /// The setting that the layers are in.
  final String channel;

  /// The only layer to show.
  final int? layer;
  const BlockRequest.ground(Json this.biome) : layers = const <dynamic>[], channel = '', layer = null;
  const BlockRequest.layers(this.layers, {this.channel = 'layers', this.layer}) : biome = null;
}

/// Sketched blocks. [unresolved] names what the pack does not have.
typedef BlockSketch = ({Model model, List<String> unresolved});
