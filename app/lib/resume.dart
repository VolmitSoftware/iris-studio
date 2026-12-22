part of 'studio.dart';

extension _Resume on _Studio {
  /// Called only by the file-based preview between successful builds. Never
  /// reload an unfinished wizard, a modal editor or an unsaved revision.
  String? checkpoint() {
    if (!mounted ||
        busy ||
        generating ||
        session != null ||
        previewLink != null ||
        dirty ||
        invalid.isNotEmpty ||
        dialog != null ||
        drawer.isNotEmpty ||
        draft != null ||
        choose != null) {
      return null;
    }
    if (history == null) return '{}';
    if (!recent.containsKey(draftId)) return null;
    return workspaceState();
  }

  String workspaceState() {
    rememberEditor();
    return jsonEncode({
      'id': draftId,
      'tab': tab,
      'view': view,
      'file': path,
      'lastToolFile': lastToolFile,
      'recentEditors': recentEditors.toList(),
      'pane': pane,
      'crumbs': crumbs,
      'editors': {
        for (final entry in editors.entries)
          entry.key: {
            'trail': entry.value.trail,
            'pane': entry.value.pane,
            'filter': entry.value.filter,
            'selected': entry.value.selected,
          },
      },
      'x': mapX,
      'z': mapZ,
      'chunkX': cx,
      'chunkZ': cz,
      'region': explorer?.terrainSlice,
      'caves': explorer?.caveSlice,
      'caveRegion': caveUI.region,
      'cameras': {
        for (final file in editors.keys) file: ?resourceCameras[file],
      },
      'scale': mapScale,
      'seed': seed,
      'side': showSide,
      'sideWidth': sideWidth,
      'waterTab': waterUI.tab,
      'tier': waterUI.tier,
      'waterView': waterUI.view,
      if (waterUI.area case final area?) 'waterArea': [area.x, area.z, area.span],
      'waterCamera': waterUI.cameras['3D'],
    });
  }

  // Keep UI preferences separate from the pack and its undo journal. Queue
  // the write so an immediate reopen waits for it, even on slow storage.
  void saveWorkspace() {
    if (dirty || session != null || !recent.containsKey(draftId)) return;
    final key = 'workspace-$draftId', snapshot = workspaceState();
    saving = saving.then((_) => host.write(key, snapshot)).catchError((
      Object _,
    ) {
      if (mounted && history == null) {
        setState(
          () => message = 'Draft saved. Could not save the workspace layout.',
        );
      }
    });
  }

  Future<StoredDraft> storedDraft(String id) async {
    await saving;
    final StoredDraft? saved = await host.drafts.load(id);
    if (saved == null) throw StateError('Draft is missing');
    await preparePack(saved.pack);
    return saved;
  }

  Future<void> reopenDraft(String id) async {
    sketches.prepare();
    final StoredDraft saved = await storedDraft(id);
    Json? workspace;
    try {
      final raw = await host.read('workspace-$id');
      final Object? state = raw == null ? null : jsonDecode(raw);
      if (state is Json && state['id'] == id) workspace = state;
    } catch (_) {
      // A missing or unreadable layout uses the normal starting view.
    }
    if (!mounted) return;
    load(saved.pack, id, saved);
    if (workspace != null) restoreWorkspace(workspace, saved);
  }

  Future<void> resumeSavedView() async {
    final raw = host.takeCheckpoint();
    if (raw == null || raw.isEmpty || raw == '{}') return;
    final state = jsonDecode(raw);
    if (state is! Json || !recent.containsKey(state['id'])) return;
    sketches.prepare();
    final StoredDraft saved = await storedDraft(state['id']);
    if (!mounted ||
        history != null ||
        draft != null ||
        choose != null ||
        busy) {
      return;
    }
    setState(() {
      load(saved.pack, state['id'], saved);
      restoreWorkspace(state, saved);
    });
  }

  void restoreWorkspace(Json state, StoredDraft stored) {
    final Pack source = stored.pack;
    try {
      if (state['editors'] case final Json saved) {
        for (final entry in saved.entries) {
          if (!source.files.containsKey(entry.key)) continue;
          final v = entry.value;
          if (v is Json &&
              v['trail'] is List &&
              v['pane'] is String &&
              v['filter'] is String &&
              v['selected'] is String) {
            editors[entry.key] = (
              trail: List.of(v['trail']),
              pane: v['pane'],
              filter: v['filter'],
              selected: v['selected'],
            );
          }
        }
      }
      final selected = state['file'];
      if (source.files.containsKey(selected)) path = selected;
      final toolFile = state['lastToolFile'];
      if (toolFile is String && source.files.containsKey(toolFile)) {
        lastToolFile = toolFile;
      }
      final recent = state['recentEditors'];
      final order = recent is List
          ? recent.whereType<String>().where(editors.containsKey).toSet()
          : <String>{};
      recentEditors
        ..clear()
        ..addAll(editors.keys.where((name) => !order.contains(name)))
        ..addAll(order);
      if (state['tab'] == 'Resources' && editors.containsKey(path)) {
        recentEditors
          ..remove(path)
          ..add(path);
      }
      trimEditors();
      mapX = state['x'];
      mapZ = state['z'];
      if (state['chunkX'] case final int x) cx = x.clamp(-1875000, 1874999);
      if (state['chunkZ'] case final int z) cz = z.clamp(-1875000, 1874999);
      final terrain = SliceCamera.read(state['region']);
      final caves = SliceCamera.read(state['caves']);
      if (terrain != null || caves != null) {
        explorer = LiveRegion(host, refresh, sketches)
          ..terrainSlice = terrain
          ..caveSlice = caves;
      }
      caveUI.region = state['caveRegion'] != false;
      if (state['cameras'] case final Json cameras) {
        for (final file in editors.keys) {
          if (SliceCamera.read(cameras[file]) case final camera?) {
            resourceCameras[file] = camera;
          }
        }
      }
      mapScale = (state['scale'] as num).toDouble();
      seed = state['seed'];
      showSide = state['side'];
      if (state['sideWidth'] case final num width) {
        sideWidth = width.toDouble().clamp(200.0, 4096.0);
      }
      waterUI.tab = state['waterTab'];
      waterUI.view = state['waterView'];
      if (state['waterArea'] case [int x, int z, num span]
          when x.abs() <= 30000256 && z.abs() <= 30000256 && span >= 96 && span <= 8192) {
        waterUI.area = (x: x, z: z, span: span.toDouble());
      }
      if (SliceCamera.read(state['waterCamera']) case final camera?) {
        waterUI.cameras['3D'] = camera;
      }
      waterUI.tier = state['tier'];
      final savedView = state['view'];
      if (_views.any((v) => v.name == savedView)) view = savedView;
      switch (state['tab']) {
        case 'Tool' when _toolTypes.containsKey(view):
          tab = 'Tool';
          pane = 'Design';
          if (toolFiles.isNotEmpty && !toolFiles.contains(path)) {
            path = toolFiles.first;
          }
        case 'References':
          tab = 'References';
        case 'Resources':
          if (editors.containsKey(path)) {
            returnToEditor(path);
          } else {
            openResource(
              path,
              trail: List<dynamic>.of(state['crumbs']),
              section: state['pane'],
              remember: false,
            );
          }
        case 'Overview' || 'History' || 'Export':
          tab = state['tab'];
        default:
          if (!_tiles.containsKey(view) &&
              view != '3D world' &&
              view != 'Iris checks' &&
              view != 'Pregeneration') {
            view = 'Biomes';
          }
      }
    } catch (_) {
      load(source, draftId, stored);
      message = 'Draft opened with the default workspace layout.';
    }
  }
}
