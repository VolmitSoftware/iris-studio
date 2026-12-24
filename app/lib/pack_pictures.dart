part of 'studio.dart';

typedef _SmallPicture = ({Raster? image, PreviewInputs inputs});

/// Small pictures of files, as long as nothing that they show changes.
class _SmallPictures {
  static const int _most = 400;
  final Map<(String, Atlas), _SmallPicture> _drawn = <(String, Atlas), _SmallPicture>{};

  _SmallPicture? ready(Pack pack, Atlas atlas, String file) => switch (_drawn[(file, atlas)]) {
    final _SmallPicture known when known.inputs.matches(pack) => known,
    _ => null,
  };

  Raster? draw(Pack pack, Atlas atlas, NoiseAtlas noise, int seed, String file) {
    final PackTrace trace = PackTrace(pack, noise);
    final Raster? image = drawSmall(trace, atlas, noise, seed, file);
    _drawn.remove((file, atlas));
    if (_drawn.length >= _most) _drawn.remove(_drawn.keys.first);
    _drawn[(file, atlas)] = (image: image, inputs: trace.inputs);
    return image;
  }
}

extension _PackPictures on _Studio {
  /// The icon of the kind of [file].
  Widget fileIcon(String file, {double size = 16}) => art(switch (nameOf(file).kind) {
    PackKind.biomes when history != null && index.caveBiomes.contains(file) => 'caves',
    final PackKind kind => kind.icon,
  }, size: size);

  /// A small picture of [file], or the icon of its kind. It is drawn after the page around it
  /// is shown.
  Widget filePicture(String file, double size) {
    final Pack source = pack;
    final Atlas atlas = widget.atlas;
    final Widget icon = SizedBox(width: size, height: size, child: Center(child: fileIcon(file)));
    if (!source.files.containsKey(file)) return icon;
    final _SmallPicture? known = smallPictures.ready(source, atlas, file);
    if (known != null && known.image == null) return icon;
    return _Drawn(
      known?.image ?? (file, source, atlas),
      known?.image,
      () => switch (smallPictures.draw(source, atlas, noiseAtlas, seed, file)) {
        final Raster image => image,
        null => throw const FormatException('No picture'),
      },
      alt: '',
      width: size,
      height: size,
      keep: true,
      blank: icon,
    );
  }
}
