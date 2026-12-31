part of 'studio.dart';

/// Saves a file of a 3D view. The view adds the ending to the name it was given.
typedef _SaveView = void Function(String ending, Future<Uint8List> Function(_Studio app) file);

extension _ViewFiles on _Studio {
  _SaveView saveAs(String name) =>
      (String ending, Future<Uint8List> Function(_Studio app) file) => run(() async {
        await host.save('$name$ending', await file(this));
      });
}

/// The menu with the files that a 3D view of real blocks can save.
class _Download extends StatelessWidget {
  final double height, padding;
  final void Function() picture;
  final void Function(BlockFormat format) blocks;
  final String Function() size;
  const _Download({
    required this.height,
    required this.padding,
    required this.picture,
    required this.blocks,
    required this.size,
  });

  @override
  Widget build(BuildContext context) => _MenuTool(
    'Download',
    ArcaneIcon.download,
    height: height,
    padding: padding,
    items: <ArcaneMenuItem>[
      MenuItemAction(label: 'Picture', onSelect: picture),
      for (final (BlockFormat format, String name) in const <(BlockFormat, String)>[
        (BlockFormat.schematic, 'Schematic'),
        (BlockFormat.object, 'Iris object'),
      ])
        MenuItemAction(
          label: name,
          description: size(),
          onSelect: () => blocks(format),
        ),
    ],
  );
}
