part of 'studio.dart';

extension _Agents on _Studio {
  void _checkEditor() {
    if (!mounted ||
        busy ||
        draft != null ||
        invalid.isNotEmpty ||
        choose != null ||
        dialog != null ||
        drawer.isNotEmpty) {
      throw const FormatException('Finish the current editor action first.');
    }
  }

  void _allowAgent(AgentPort port, String mode) {
    final History project = history!;
    void checkEditor() {
      if (history != project) throw const FormatException('Finish the current editor action first.');
      _checkEditor();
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
              'view': switch (tab) {
                'Resources' when inWater => PackKind.water.title,
                'Resources' => pane,
                'Maps' when onMap => layerTitle(mapLayer),
                'Maps' when regionCaves => _caveWindow,
                _ => _shownPlace,
              },
              'path': tab == 'Maps' ? worldThing : path,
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
                if (!const <String>['Design', 'Settings', 'Source', 'Uses'].contains(section)) {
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

  Widget agentAccess(AgentPort port) => Container(
    constraints: const BoxConstraints(maxWidth: 560),
    child: stack(<Widget>[
      bar(<Widget>[
        for (final (String mode, bool active) in <(String, bool)>[
          ('Off', !port.active),
          ('Read only', port.active && !port.editing),
          ('Edit draft', port.active && port.editing),
        ])
          tool(mode, () => _allowAgent(port, mode), active: active),
      ]),
      group('Command for an MCP client', flush: true),
      Container(
        color: paint.inset,
        child: inset(label(port.command, mono: true, size: 12, wrap: true, selectable: true)),
      ),
    ], gap: 10),
  );
}
