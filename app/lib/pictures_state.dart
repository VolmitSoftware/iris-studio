part of 'studio.dart';

/// What the pictures of files remember. The editors in Pack and the views each have their
/// own, so neither moves the other.
class _Pictures {
  _PaletteState palettes = _PaletteState();
  final _ObjectState objects = _ObjectState();
  final _DesignerState designer = _DesignerState();
  _Comparison comparison = _Comparison();
  _NoiseState noise = _NoiseState();
  _ImageState images = _ImageState();
  _CaveState caves = _CaveState();
  _StructureState structures = _StructureState();
  _WaterState water = _WaterState();
  _ModelMonitor? current;
  List<Model> models = <Model>[];
  String galleryPath = '';
  int modelIndex = 0;

  /// What the wall of the noise atlas and the canvas of the noise designs remember. Both are
  /// made by the code that draws them, which a browser loads when it is needed.
  _AtlasState? atlas;
  _DesignState? designs;

  /// The objects of the area on the map take the place of the legend while [areaOpen].
  _AreaState? area;
  bool areaOpen = false;

  void close() {
    designer.fields.clear();
    designs?.stop();
  }

  /// The models belong to one revision of the pack.
  void clearModels() {
    models = <Model>[];
    galleryPath = '';
  }

  /// What Iris drew over a preview link goes with the link.
  void unlink() {
    water.link = null;
    noise.source = null;
    images.clearSample();
    caves.revision = null;
    structures.revision = null;
    comparison.invalidate();
    designer.exact = false;
    clearModels();
  }

  void useNewBlocks() {
    objects._icons.clear();
    designer.icons.clear();
  }
}

/// The state of the side on screen, under the names that the pictures use.
extension _PicturesOf on _Studio {
  _Pictures get pictures => side == Side.views ? viewPictures : packPictures;

  _PaletteState get paletteUI => pictures.palettes;
  _ObjectState get objectUI => pictures.objects;
  _DesignerState get designer => pictures.designer;
  _Comparison get comparison => pictures.comparison;
  _NoiseState get noiseUI => pictures.noise;
  set noiseUI(_NoiseState next) => pictures.noise = next;
  _ImageState get imageUI => pictures.images;
  _CaveState get caveUI => pictures.caves;
  _StructureState get structureUI => pictures.structures;
  _WaterState get waterUI => pictures.water;
  set waterUI(_WaterState next) => pictures.water = next;

  _ModelMonitor? get currentModel => pictures.current;
  set currentModel(_ModelMonitor? next) => pictures.current = next;
  List<Model> get models => pictures.models;
  set models(List<Model> next) => pictures.models = next;
  String get galleryPath => pictures.galleryPath;
  set galleryPath(String next) => pictures.galleryPath = next;
  int get modelIndex => pictures.modelIndex;
  set modelIndex(int next) => pictures.modelIndex = next;
}
