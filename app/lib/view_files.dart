part of 'studio.dart';

/// Saves a file of a 3D view. The view adds the ending to the name it was given.
typedef _SaveView = void Function(String ending, Future<Uint8List> Function(StudioHost host) file);

extension _ViewFiles on _Studio {
  _SaveView saveAs(String name) =>
      (String ending, Future<Uint8List> Function(StudioHost host) file) => run(() async {
        await host.save('$name$ending', await file(host));
      });
}

/// The menu with the files that a 3D view of real blocks can save.
class _Download extends StatefulWidget {
  final double height, padding;
  final void Function() picture;
  final void Function(BlockFormat format) blocks;
  final String Function(BlockFormat format) size;
  const _Download({
    required this.height,
    required this.padding,
    required this.picture,
    required this.blocks,
    required this.size,
  });

  @override
  State<_Download> createState() => _DownloadState();
}

class _DownloadState extends State<_Download> {
  bool _hover = false, _open = false;

  @override
  Widget build(BuildContext context) {
    final StudioColors colors = StudioColors(context.isDark);
    return OnHover(
      action: (bool hover) {
        if (mounted && hover != _hover) setState(() => _hover = hover);
      },
      child: Tooltip(
        message: 'Download',
        child: ArcaneDropdownMenu(
          triggerLabel: 'Download',
          alignment: DropdownAlignment.right,
          onOpenChange: (bool open) {
            if (mounted) setState(() => _open = open);
          },
          trigger: Container(
            height: widget.height,
            padding: EdgeInsets.symmetric(horizontal: widget.padding),
            decoration: BoxDecoration(
              color: _open ? colors.toggle : _hover ? colors.hover : null,
              borderRadius: Radius.xs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(width: 0, height: widget.height),
                ArcaneIcon.download(size: IconSize.sm),
              ],
            ),
          ),
          items: <ArcaneMenuItem>[
            MenuItemAction(label: 'Picture', onSelect: widget.picture),
            for (final (BlockFormat format, String name) in const <(BlockFormat, String)>[
              (BlockFormat.schematic, 'Schematic'),
              (BlockFormat.object, 'Iris object'),
            ])
              MenuItemAction(
                label: name,
                description: widget.size(format),
                onSelect: () => widget.blocks(format),
              ),
          ],
        ),
      ),
    );
  }
}
