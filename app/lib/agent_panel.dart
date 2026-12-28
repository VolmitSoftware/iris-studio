part of 'studio.dart';

extension _Agents on _Studio {
  void agentPanel(AgentPort port) {
    final project = history!;
    void checkEditor() {
      if (!mounted ||
          history != project ||
          busy ||
          draft != null ||
          invalid.isNotEmpty ||
          choose != null ||
          dialog != null ||
          drawer.isNotEmpty) {
        throw const FormatException('Finish the current editor action first.');
      }
    }

    Future<String?> edit(Pack before, Pack after) async {
      checkEditor();
      if (project.current != before) {
        throw const FormatException('Draft changed. Read the project again.');
      }
      change(() {
        project.edit(after);
        numbers.clear();
        if (before.files[path] != after.files[path]) {
          crumbs.clear();
          selectedKey = filter = '';
          expandedSettings.remove(path);
        }
      });
      await saving;
      return draftFailure;
    }

    void access(String mode) {
      try {
        if (mode == 'Off') {
          port.stop();
        } else {
          port.start(
            AgentDraft(
              atlas: () => widget.atlas,
              schemas: widget.schemas,
              sketches: sketches,
              current: () => project.current,
              index: () => inspector.index(project.current),
              selection: () => {
                'view': switch (side) {
                  Side.pack => tab == 'Resources' ? pane : tab,
                  Side.iris => irisPage,
                  Side.views => onMap ? layerTitle(mapLayer) : view,
                },
                'path': onScreen?.file ?? path,
                'seed': seed,
                'regionX': regionGrid.at(cx * 16),
                'regionZ': regionGrid.at(cz * 16),
                'saving': dirty,
                'detached': windows.keys.toList(),
                'views': places,
              },
              edit: mode == 'Edit draft' ? edit : null,
              reveal: (file, section) {
                checkEditor();
                if (file.isEmpty) {
                  if (!showPlace(section)) throw const FormatException('Unknown view.');
                } else {
                  if (![
                    'Settings',
                    'Preview',
                    'Design',
                    'Source',
                    'Uses',
                    'File',
                  ].contains(section)) {
                    throw const FormatException('Unknown resource section.');
                  }
                  openResource(file, section: section);
                }
              },
            ),
          );
        }
        setState(() => message = '');
      } catch (_) {
        port.stop();
        setState(() => message = 'Could not open the local MCP connection.');
      }
    }

    panel(
      'Agent access (MCP)',
      (w, h) => scroll(
        stack([
          label(pack.key, bold: true),
          bar([
            for (final mode in ['Off', 'Read only', 'Edit draft'])
              tool(
                mode,
                () => access(mode),
                active:
                    mode ==
                    (!port.active
                        ? 'Off'
                        : port.editing
                        ? 'Edit draft'
                        : 'Read only'),
              ),
          ]),
          hint(
            'While enabled, local programs running as your user can inspect this pack, read diagnostics and request preview images. Closing the project ends access.',
          ),
          hint(
            'Edit draft also allows undoable changes to pack resources. The agent cannot apply changes to a server, export files or deploy.',
          ),
          rule(),
          label('Connect an MCP client', bold: true),
          hint(
            'Use the following executable as a local stdio command with no arguments.',
          ),
          Container(
            color: paint.inset,
            child: inset(
              label(
                port.command,
                mono: true,
                size: 12,
                wrap: true,
                selectable: true,
              ),
            ),
          ),
          hint(
            'Ask the agent to render a tree variant, adjust a branch and compare the images using the same seed.',
          ),
        ], gap: 10),
        h,
      ),
    );
  }
}
