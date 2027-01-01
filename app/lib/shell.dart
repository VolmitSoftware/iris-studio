part of 'studio.dart';

/// The panel over the screen, with a state of its own for [_Shell.setPanel].
class _OpenPanel extends StatefulWidget {
  final _Studio app;
  final double width, height;
  const _OpenPanel(this.app, this.width, this.height);
  @override
  State<_OpenPanel> createState() => _OpenPanelState();
}

class _OpenPanelState extends State<_OpenPanel> {
  @override
  void initState() {
    super.initState();
    widget.app._openPanel = this;
  }

  @override
  void dispose() {
    if (widget.app._openPanel == this) widget.app._openPanel = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: <Widget>[
    Positioned.fill(child: widget.app.shade(widget.app.dismissPanel)),
    widget.app.overlay(widget.width, widget.height),
  ]);
}

extension _Shell on _Studio {
  Widget later(Widget Function() part) => _mountsLater ? _Later(part) : part();

  Widget shell(double w, double h) {
    final project = history != null && draft == null && choose == null;
    if (project) visits.record(this);
    servers.keep();
    if (project && !inRegion && dialog == null) restRegion();
    final contentH = math.max(1.0, h - 64);
    final side = project && !narrow && showSide ? panelWidth : 0.0;
    if (history != null) live?.follow(pack, seed, cx, cz, link: previewLink);
    if (history != null && (windows.containsKey(_worldWindow) || windows.containsKey(_caveWindow))) {
      explorer?.follow(pack,seed,cx,cz,link:previewLink);
    }
    if (explorer case final LiveRegion session?) heardRegion(regionView, session);
    final dockMax = math.max(330.0,w - side - 475);
    final dock = math.min(w, paneWidth('Live region',(w * .34).clamp(360.0,740.0),330,dockMax));
    final split = live != null && !liveDetached && project && w - side - dock >= 475;
    final inner = w - side - (split ? dock : 0);
    final Widget content = switch ((choose != null, draft != null, project)) {
      (true, _, _) => blocks(w, contentH),
      (_, true, _) => wizard(w, contentH),
      (_, _, true) => workspace(inner, contentH),
      _ => welcome(w, contentH),
    };
    return Container(
      width: w,
      height: h,
      color: paint.editor,
      child: Stack(
        clipOverflow: true,
        children: [
          SizedBox(width: w, height: h),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 37,
            child: toolbar(w, project),
          ),
          Positioned(left: 0, right: 0, top: 37, height: 1, child: rule()),
          Positioned(
            left: side,
            top: 38,
            width: inner,
            height: contentH,
            child: later(() => content),
          ),
          if (live != null && !liveDetached)
            Positioned(
              left: project && !liveDetached ? w - dock : w,
              top: 38,
              width: dock,
              height: contentH,
              child: livePanel(live!, contentH),
            ),
          if (live!=null && !liveDetached && project && w>dock)
            Positioned(left:w-dock-3,top:38,width:6,height:contentH,
              child:resizeEdge((delta)=>setState((){
                paneWidths['Live region']=(paneWidth('Live region',dock,330,dockMax)-delta).clamp(330,dockMax);
              }),label:'Resize Live region')),
          if (project && (narrow ? mobileMenu : showSide)) ...[
            if (narrow)
              Positioned.fill(
                top: 38,
                bottom: 26,
                child: shade(() => setState(() => mobileMenu = false)),
              ),
            Positioned(
              left: 0,
              top: 38,
              width: panelWidth,
              height: contentH,
              child: Container(
                color: paint.navigation,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: sidebar(panelWidth - 1, contentH)),
                  Container(width: 1, height: contentH, color: paint.border),
                ]),
              ),
            ),
            if (!narrow)
              Positioned(
                left: panelWidth - 6,
                top: 38,
                width: 6,
                height: contentH,
                child: resizeEdge(
                  (dx) => setState(
                    () => sideWidth = (panelWidth + dx).clamp(200.0, w * .4),
                  ),
                ),
              ),
          ],
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 26,
            child: footer(w, project),
          ),
          if (message.isNotEmpty && dialog == null && drawer.isEmpty)
            Positioned(
              right: 8,
              bottom: 32,
              width: math.min(w - 16, 540),
              child: island(
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: inset(
                        label(readable(message), wrap: true, selectable: true),
                        x: 8,
                      ),
                    ),
                    if (message == AssetsUnavailable.text) ?reloadTool(),
                    if (servers.canRestore) action('Undo', servers.restoreForgotten),
                    tool(
                      'Dismiss',
                      () => setState(() => message = ''),
                      icon: ArcaneIcon.x,
                    ),
                  ],
                ),
                border: true,
              ),
            ),
          if (drawer.isNotEmpty || dialog != null)
            Positioned.fill(key: const ValueKey<String>('panel'), child: _OpenPanel(this, w, h)),
          if (dropping && _takesFiles) Positioned.fill(key: const ValueKey<String>('drop'), child: dropHint(w, h)),
          ...paneWindows(),
        ],
      ),
    );
  }

  Widget shade(void Function() fn) =>
      PlatformSlot(shadeSlot, fn, fallback: const SizedBox.shrink());
  void closePanel() => setState(() {
    drawer = '';
    dialog = null;
    dialogName = '';
    dismiss = null;
    message = '';
  });

  /// Closes the picker first when one covers a panel.
  void dismissPanel() {
    final void Function()? cancel = dismiss;
    if (cancel == null || dialog == null) return closePanel();
    setState(() {
      dismiss = null;
      message = '';
      cancel();
    });
  }

  /// Changes what only the open panel shows. The screen behind it stays.
  void setPanel(void Function() change) => switch (_openPanel) {
    final _OpenPanelState open => open.setState(change),
    null => setState(change),
  };

  void panel(
    String name,
    Widget Function(double, double) builder, {
    double? height,
    bool fits = false,
  }) => setState(() {
    drawer = '';
    dialogName = name;
    dialogHeight = height;
    dialogFits = fits;
    dialog = builder;
    dismiss = null;
    message = '';
    mobileMenu = false;
  });

  Widget overlay(double w, double h) {
    final small = drawer == 'Theme';
    // New biome fits its fields where no picture is beside them.
    final wideDialog = drawer.isEmpty && !dialogFits &&
        (dialogName == 'Object placement' || dialogName == 'New biome' || dialogName == 'Fix leaves');
    final width = math.min(
      w - 18,
      small
          ? 240.0
          : wideDialog ? 1040.0
          : drawer == 'Shortcuts'
          ? 500.0
          : 680.0,
    );
    final draftPanel =
        drawer.isEmpty &&
        (dialogName == 'Unsaved draft' || dialogName == 'Saving draft');
    final height = math.min(
      h - 24,
      draftPanel
          ? (dialogName == 'Saving draft' ? 155.0 : 394.0)
          : small
          ? 148.0
          : wideDialog ? 720.0
          : dialogName == 'Block textures unavailable' ? 210.0
          : math.min(dialogHeight ?? 664.0, 664.0),
    );
    // As high as what it shows, and in a place that does not depend on that.
    final bool fits = drawer.isEmpty && dialogFits;
    final inner = width - 26;
    final double top = small
        ? 38
        : fits
        ? h * .2
        : (h - height) / 2;
    final double available = (fits ? h - top - 24 : height) - 54 - (message.isEmpty ? 0 : 46);
    return Positioned(
      key: ValueKey((drawer,dialogName)),
      top: top,
      left: small ? w - width - 9 : (w - width) / 2,
      width: width,
      height: fits ? null : height,
      child: island(
        stack([
          Row(
            children: [
              Expanded(
                child: inset(
                  drawer.isEmpty && (fits || dialogHeight != null)
                      ? label(dialogName, size: 14, bold: true)
                      : heading(drawer.isEmpty ? dialogName : drawer),
                  x: 8,
                  y: 0,
                ),
              ),
              tool('Close', dismissPanel, icon: ArcaneIcon.x),
            ],
          ),
          rule(),
          if (message.isNotEmpty)
            Row(children: [
              Expanded(child: SizedBox(height: 42, child: scroll(label(readable(message), wrap: true), 42))),
              if (message == AssetsUnavailable.text) ?reloadTool(),
            ]),
          inset(
            switch (drawer) {
              'Theme' => stack([
                for (final mode in ['Match system', 'Light', 'Dark'])
                  rowItem(
                    mode,
                    () {
                      setState(() => look = mode);
                      unawaited(
                        host.write('appearance', mode).catchError((
                          Object error,
                        ) {
                          if (mounted) {
                            setState(
                              () => message = 'Could not save theme. ${problemText(error)}',
                            );
                          }
                        }),
                      );
                      closePanel();
                    },
                    active: mode == look,
                    trailing: mode == look
                        ? ArcaneIcon.check(size: IconSize.sm)
                        : null,
                  ),
              ], gap: 0),
              'Shortcuts' => scroll(_shortcutList(), available),
              _ when fits => ArcaneScrollArea(maxHeight: math.max(1, available), child: dialog!(inner, available)),
              _ => dialog!(inner, available),
            },
            x: 8,
            y: 0,
          ),
        ], gap: 4),
        border: true,
      ),
    );
  }

  Widget _shortcutList() {
    Widget row(String name, Widget icon, String key, void Function() open) => rowItem(name, () {
      closePanel();
      open();
    }, leading: icon, trailing: keycap(key));
    Widget use(String name, String keys) => SizedBox(
      height: 26,
      child: inset(Row(children: <Widget>[
        Expanded(child: label(name)),
        label(keys, muted: true, size: 12),
      ]), x: 8, y: 0),
    );
    return stack(<Widget>[
      group('Pages'),
      for (final TreePlace place in treePlaces)
        if (place.key.isNotEmpty) row(place.name, art(place.icon), place.key, () => showPlace(place.name)),
      group('Map layers'),
      for (final MapLayer item in studioLayers) row(item.name, art(item.icon), item.key, () => showLayer(item.id)),
      group('Map'),
      use('Refresh', 'R'),
      use('Grid', 'G'),
      use('Shading', 'S'),
      use('Borders', 'B'),
      use('Water', 'W'),
      use('Move', 'Arrow keys'),
      group('Parts of an object'),
      use('Move up or down', 'Ctrl or Command Up, Down'),
      use('Move onto the neighbor above', 'Ctrl or Command Right'),
      use('Move out of its parent', 'Ctrl or Command Left'),
      use('Delete', 'Delete'),
      group('Noise design'),
      use('Move', 'Arrow keys'),
      use('Copy', 'Ctrl or Command D'),
      use('Delete', 'Delete'),
      group('Studio'),
      use('Back and forward', 'Mouse buttons 4 and 5'),
      use('Search', 'Ctrl or Command K'),
      use('Search settings', 'Ctrl or Command F'),
      use('Delete what is selected or open', 'Delete'),
      use('Undo', 'Ctrl or Command Z'),
      use('Redo', 'Ctrl or Command Shift Z'),
      use('Dimension', 'Ctrl or Command E'),
      use(exportPage, 'Ctrl or Command S'),
      use('Close', 'Escape'),
    ], gap: 0);
  }

  Widget toolbar(double w, bool project) {
    final name = choose != null
        ? 'Blocks'
        : draft != null
        ? 'New dimension'
        : !project
        ? 'Iris Studio'
        : pack.key;
    return part((
      w,
      host.titleInset,
      name,
      project ? (issues, history!.canUndo, history!.canRedo) : null,
    ), () => _toolbar(w, project, name));
  }

  Widget _toolbar(double w, bool project, String name) {
    return Container(
      color: paint.panel,
      padding: EdgeInsets.only(left:host.titleInset+8,right:8,top:4,bottom:5),
      child: Row(
        spacing: 4,
        children: [
          if (project)
            tool(
              'Toggle sidebar',
              () => setState(() {
                if (narrow) {
                  mobileMenu = !mobileMenu;
                } else {
                  showSide = !showSide;
                }
              }),
              icon: ArcaneIcon.panelLeft,
            ),
          if(project)
            tool('Projects',()=>navigate('Projects'),icon:ArcaneIcon.folderOpen,tip:'Return to projects'),
          if (!project || w >= 600)
            Container(
              constraints: BoxConstraints(
                maxWidth: project ? math.min(200, w * .19) : w * .45,
              ),
              padding: const EdgeInsets.only(left: 6, right: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (!project) art('world-3d', size: 18),
                  Flexible(child: label(name, size: 14, bold: true)),
                ],
              ),
            ),
          const Spacer(),
          if (project) ...[
            issueIndicator(),
            if (w >= 760) divider(),
            tool(
              'Undo',
              history!.canUndo ? () => revision(-1) : null,
              icon: ArcaneIcon.undo2,
            ),
            tool(
              'Redo',
              history!.canRedo ? () => revision(1) : null,
              icon: ArcaneIcon.redo2,
            ),
            if (w >= 760) divider(),
          ],
          if (!project || w>=460)
            tool('Theme', () => setState(() => drawer = 'Theme'),icon:ArcaneIcon.sunMoon),
        ],
      ),
    );
  }

  Widget footer(double w, bool project) {
    final text = project ? status : 'Iris Studio $irisVersion   /   ${widget.atlas.sourceLabel}';
    return part((
      w,
      text,
      assets.mediaProblem != null,
      busy,
      downloading,
      official,
      newerCommit,
      generating ? (activity, watch.elapsed.inSeconds, fraction) : null,
      project
          ? (
              onMap ? (hover, mapX, mapZ) : null,
              draftFailure != null,
              dirty,
              switch (folderLink) { final _FolderLink link? => folderState(link), null => null },
              serverLine,
            )
          : null,
    ), () => _footer(w, project, text));
  }

  Widget _footer(double w, bool project, String text) => Container(
    color: paint.panel,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      spacing: 10,
      children: [
        if (!generating || w > 620)
          Expanded(
            // Whatever changes its width stays inside this child, so the buttons beside it never move.
            child: Row(spacing: 10, children: [
              if (assets.mediaProblem != null)
                tool('Textures offline', texturesPanel, height: 22, icon: ArcaneIcon.imageOff),
              Expanded(
                child: label(
                  text,
                  muted: true,
                  size: 11,
                ),
              ),
              if (project && !generating && !busy) ...[
                if (hover.isNotEmpty && onMap && w > 560)
                  Expanded(flex: 2, child: _ReadoutLabel(readout, (text) => label(text, size: 11))),
                if (draftFailure == null && w > 760)
                  label(
                    switch (folderLink) {
                      final _FolderLink link? when !folderState(link).$2 => folderState(link).$1,
                      _ => dirty ? 'Saving draft…' : 'Draft saved',
                    },
                    muted: true,
                    size: 11,
                  ),
                if (onMap && w > 540)
                  label('X $mapX   Z $mapZ', size: 11, mono: true),
              ],
            ]),
          ),
        if (generating || busy) ...[
          Expanded(
            flex: 2,
            child: label(
              generating
                  ? '$activity  ·  ${watch.elapsed.inSeconds}s'
                  : downloading == null
                  ? 'Opening or saving files…'
                  : 'Downloading ${downloading!.$1.title}   ${downloading!.$2}',
              size: 11,
            ),
          ),
          if (generating && fraction != null && w > 620)
            label('${(fraction!.clamp(0,1)*100).round()}%',mono:true,size:11),
          if (generating)
            tool('Cancel', () => setState(cancelGeneration), height: 22),
        ] else if (project) ...[
          if (newerCommit != null && tab != overviewPage && w > 640) tool(_commitName, () => navigate(overviewPage), height: 22, active: true),
          if (draftFailure != null)
            tool('Unsaved', () => recoverDraft(leaving: false), height: 22),
          if (folderLink case final _FolderLink link? when folderState(link).$2)
            tool(folderState(link).$1, () => navigate(linkedPage), height: 22),
          if (serverLine case final (String, String) line?) serverButton(line),
        ] else if (w > 540)
          label(
            host.hasEngine ? 'Local Iris engine' : 'Offline authoring',
            muted: true,
            size: 11,
          ),
        if(project)...[
          if(w<460) tool('Theme',()=>navigate('Theme'),height:22,icon:ArcaneIcon.sunMoon),
          tool('Shortcuts',()=>navigate('Shortcuts'),height:22,icon:ArcaneIcon.keyboard,tip:'Keyboard shortcuts (/)'),
        ],
      ],
    ),
  );

  void revision(int delta) {
    pictures.designs?.commit();
    final Pack before = pack;
    change(() {
      if (delta < 0) {
        history!.undo();
      } else {
        history!.redo();
      }
      followRename(before);
      designer.followRevision(before, pack);
      crumbs.clear();
      expandedSettings.remove(path);
      selectedKey = '';
      filter = '';
      drawer = '';
      dialog = null;
    });
  }

  void navigate(String name) {
    rememberEditor();
    if (name == 'Theme' || name == 'Shortcuts') {
      setState(() => drawer = name);
      return;
    }
    if (name == 'Projects') {
      returnToProjects();
      return;
    }
    if (name == linkedPage) findEditors();
    leaveScreen();
    setState(() {
      mobileMenu = false;
      message = '';
      tab = name;
    });
  }

  bool shortcut(String key, bool command, bool shift) {
    if (!mounted) return false;
    if (key == 'MOUSEBACK' || key == 'MOUSEFORWARD') {
      return visits.move(this, key == 'MOUSEBACK' ? -1 : 1);
    }
    if (key == 'ESCAPE') {
      if (designer.letGo case final void Function() letGo?) {
        letGo();
      } else if (drawer.isNotEmpty || dialog != null) {
        dismissPanel();
      } else if (choose != null) {
        setState(() => choose = null);
      } else if (mobileMenu) {
        setState(() => mobileMenu = false);
      } else if (tree.typing && tree.searches) {
        setState(() => tree.search(''));
      } else if (pictures.designs?.leave() ?? false) {
        return true;
      } else if (doorUI.aims) {
        setState(doorUI.stop);
      } else if (filter.isNotEmpty && tab == 'Resources' && pane == 'Settings') {
        setState(() => filter = '');
      } else if (crumbs.isNotEmpty && tab == 'Resources') {
        up();
      } else if (noiseOpen) {
        closeNoise();
      } else if (wallShown && wallUI.selecting) {
        setState(wallUI.stopSelecting);
      } else if (highlighted != null && onMap && !generating) {
        highlight(null);
      } else if (spot != null && tab == 'Maps') {
        clearSpot();
      } else if (generating) {
        setState(cancelGeneration);
      } else {
        return false;
      }
      return true;
    }
    if (history == null ||
        draft != null ||
        choose != null ||
        drawer.isNotEmpty ||
        dialog != null) {
      return false;
    }
    if (tree.typing && tree.searches && (key == 'ARROWUP' || key == 'ARROWDOWN')) {
      _moveChoice(key == 'ARROWUP' ? -1 : 1);
      return true;
    }
    if (pictures.designs?.takeKey(key, command, shift) ?? false) return true;
    if (command) {
      if (key == 'K') {
        searchTree();
        return true;
      }
      if (key == 'Z') {
        revision(shift ? 1 : -1);
        return true;
      }
      if (key == 'Y') {
        revision(1);
        return true;
      }
      if (key == 'F' && tab == 'Resources' && path.endsWith('.json')) {
        findSetting();
        return true;
      }
      if (key == 'E') {
        openResource(pack.dimension);
        return true;
      }
      if (key == 'S') {
        navigate(exportPage);
        return true;
      }
      final PartStep? step = switch (key) {
        'ARROWUP' => PartStep.up,
        'ARROWDOWN' => PartStep.down,
        'ARROWRIGHT' => PartStep.into,
        'ARROWLEFT' => PartStep.out,
        _ => null,
      };
      return step != null && stepPart(step);
    }
    if (key == 'DELETE' || key == 'BACKSPACE') return deleteSelected();
    if (key == '/') {
      navigate('Shortcuts');
      return true;
    }
    if (studioLayers.where((MapLayer layer) => layer.key == key).firstOrNull case final MapLayer chosen?) {
      showLayer(chosen.id);
      return true;
    }
    if (treePlaces.where((TreePlace place) => place.key == key).firstOrNull case final TreePlace place?) {
      showPlace(place.name);
      return true;
    }
    if (onMap) {
      final double step = shift ? 128 : 32;
      final (double, double)? arrow = switch (key) {
        'ARROWLEFT' => (step, 0),
        'ARROWRIGHT' => (-step, 0),
        'ARROWUP' => (0, step),
        'ARROWDOWN' => (0, -step),
        _ => null,
      };
      if (arrow != null && mapHandle.pan != null) {
        mapHandle.pan!(arrow.$1, arrow.$2);
        return true;
      }
      if (key == 'G') {
        setState(() => grid = !grid);
        return true;
      }
      if (key == 'R') {
        renderMap(force:true);
        return true;
      }
      if (['S', 'B', 'W'].contains(key)) {
        toggleOverlay(key);
        return true;
      }
    }
    return false;
  }
}
