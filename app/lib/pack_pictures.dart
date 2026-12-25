part of 'studio.dart';

typedef _SmallPicture = ({Raster? image, PreviewInputs inputs});

/// Small pictures of files in a world, as long as nothing that they show changes, and of the styles of Iris.
class _SmallPictures {
  static const int _most = 400, _styleBytes = 16 << 20;
  final Map<(String, Atlas, int), _SmallPicture> _drawn = <(String, Atlas, int), _SmallPicture>{};
  final PictureQueue files = PictureQueue(), styles = PictureQueue(shelf: PictureShelf(_styleBytes));

  _SmallPicture? ready(Pack pack, Atlas atlas, int seed, String file) => switch (_drawn[(file, atlas, seed)]) {
    final _SmallPicture known when known.inputs.matches(pack) => known,
    _ => null,
  };

  SketchJob<Raster?> draw(Pack pack, Atlas atlas, Sketches sketches, int seed, String file) {
    final SketchJob<Raster?> job = drawSmall(pack, atlas, sketches, seed, file);
    unawaited(job.result.then((Raster? image) {
      final PreviewInputs? inputs = job.inputs;
      if (inputs == null) return;
      _drawn.remove((file, atlas, seed));
      if (_drawn.length >= _most) _drawn.remove(_drawn.keys.first);
      _drawn[(file, atlas, seed)] = (image: image, inputs: inputs);
    }, onError: (Object _) {}));
    return job;
  }
}

extension _PackPictures on _Studio {
  /// The icon of the kind of [file].
  Widget fileIcon(String file, {double size = 16}) => art(switch (nameOf(file).kind) {
    PackKind.biomes when history != null && index.caveBiomes.contains(file) => 'caves',
    final PackKind kind => kind.icon,
  }, size: size);

  /// A small picture of [file], or the icon of its kind. It is drawn after the page around it
  /// is shown. A [listed] file leaves the picture of another one to that.
  Widget filePicture(String file, double size, {bool listed = false}) {
    // Doors look like their object.
    if (file.startsWith('$doorType/') && history != null) {
      if (index.partnerIn(file) case final String object) return filePicture(object, size);
    }
    final Pack source = pack;
    final Atlas atlas = widget.atlas;
    final Widget icon = SizedBox(width: size, height: size, child: Center(child: fileIcon(file)));
    if (!source.files.containsKey(file) || listed && index.borrowsPicture(file)) return icon;
    final _SmallPicture? known = smallPictures.ready(source, atlas, seed, file);
    if (known != null && known.image == null) return icon;
    return _Sketched(
      smallPictures.files,
      known?.image ?? (file, source, atlas, seed),
      file,
      () => smallPictures.draw(source, atlas, sketches, seed, file),
      ready: known?.image,
      width: size,
      height: size,
      blank: icon,
    );
  }

  bool knowsStyle(String style) => widget.schemas.values.noise.find(style) != null;

  /// What [style] looks like in Iris.
  Widget stylePicture(String style, double size, {String alt = ''}) => _Sketched(
    smallPictures.styles,
    style,
    style,
    () => StyleTrial.sample(sketches, pack, style).map((NoiseGrid grid) => grid.image()),
    width: size,
    height: size,
    alt: alt,
  );
}
