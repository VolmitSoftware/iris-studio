part of 'studio.dart';

/// A tool edits the same resource bytes, history and links as Settings.
/// Resolve the owner again for every edit, including delayed blur events.
extension _Inspector on _Studio {
  void mutate(void Function(Json document) apply, {String? resource}) {
    final target = resource ?? path;
    if (history == null || !pack.files.containsKey(target)) return;
    try {
      final doc = pack.read(target);
      apply(doc);
      final next = pack.write(target, doc);
      change(() => history!.edit(next));
    } catch (error) {
      setState(() => message = error.toString());
    }
  }

  Widget inspectorField(
    String name,
    dynamic value,
    void Function(dynamic) write, {
    String? title,
    bool decimal = false,
    num? min,
    num? max,
    double width = 98,
    bool inline = true,
    bool live = false,
  }) {
    final field = _Scalar(
      key: ValueKey('$path/$name'),
      name: name,
      placeholder: title,
      value: value,
      schema: {
        'type': decimal ? 'number' : Schemas.kind(value),
        'minimum': ?min,
        'maximum': ?max,
      },
      write: write,
      live: live,
    );
    final caption = label(title ?? name, size: 12, muted: true);
    if (!inline) return stack([caption, field], gap: 3);
    return Row(
      spacing: 6,
      children: [
        SizedBox(width: width, child: caption),
        Expanded(child: field),
      ],
    );
  }

  void selectAsset(
    String title,
    Iterable<String> choices,
    String selected,
    void Function(String) onSelect,
  ) => pickChoice(
    title,
    selected,
    Choices.of([
      for (final file in choices)
        Choice(file, counted(index.usedBy[file]?.length ?? 0, 'reference'), file),
    ]),
    onSelect,
  );

  /// Both hosts use the same inspector layout, stacking it below the
  /// preview on screens that cannot fit the two columns.
  Widget splitView(
    double w,
    double h,
    Widget scene,
    Widget? inspector, {
    double width = 326,
    String? id,
    double minScene = 320,
    Widget? tabs,
    bool keepScene = false,
  }) {
    final key = id ?? '$view-$path';
    final maxSide = w - minScene;
    final side = paneWidth('Design controls',math.min(width,w*.49),302,maxSide);
    final controls=inspector ?? const SizedBox.shrink();
    if (previewDetached && !keepScene) {
      return stack([
        if (tab == 'Tool') ...[previewTools(w, tabs: tabs), rule()],
        scroll(inset(controls), math.max(1, h - (tab == 'Tool' ? _editorRow : 0)),
            id: 'inspector-$key'),
      ], gap: 0);
    }
    Widget viewer(double sceneWidth,double height){
      if(tab!='Tool') return scroll(scene,height,id:'scene-$key');
      return stack([
        previewTools(sceneWidth,tabs:tabs),
        rule(),
        scroll(scene,math.max(1,height-_editorRow),id:'scene-$key'),
      ],gap:0);
    }
    if (inspector == null) return viewer(w, h);
    if (maxSide < 302) {
      return scroll(
        stack([
          if(tab=='Tool') ...[previewTools(w,tabs:tabs),rule()],
          scene,
          Container(color: paint.panel, child: inset(controls, x: 10, y: 10)),
        ], gap: 0),
        h,
        id: 'narrow-$key',
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child:viewer(w-side,h)),
        paneDivider('Design controls',side,h,302,maxSide),
        Container(
          color: paint.panel,
          width: side-6,
          height: h,
          child: scroll(
            inset(controls, x: 12, y: 10),
            h,
            id: 'inspector-$key',
          ),
        ),
      ],
    );
  }

  List<String> get toolFiles => [
    for (final type in _toolTypes[view] ?? const <String>[])
      if (type == 'structures' && view == 'Procedural')
        ...index.layouts
      else
        ...?index.byType[type],
  ];

  /// The types a view has a button for. Structures with a layout are made in Pack.
  List<String> get newToolTypes => [
    for (final type in _toolTypes[view]!)
      if (!type.contains('/') && !(type == 'structures' && view == 'Procedural')) type,
  ];

  /// Leads from a view, which shows a file, to the place that changes it.
  Widget editInPack() => action('Edit in Pack', () => openResource(path, section: 'Design'));

  void selectToolFile(String file) {
    if (generating) cancelGeneration();
    setState(() {
      path = file;
      crumbs.clear();
      pane = 'Design';
      mobileMenu = false;
      viewError = message = filter = selectedKey = '';
      if (galleryPath != file) {
        models = [];
        galleryPath = '';
        objectUI.materialQuery = objectUI.material = '';
      }
    });
  }

  void _pickToolFile(String file) {
    if (dialogName == 'Select resource') closePanel();
    if (view == 'Cave explorer') caveUI.region = false;
    selectToolFile(file);
  }

  Widget toolBrowser(double w, double h) => part((
    index.tree, view, query, path, h, //
    view == 'Procedural' ? (Object.hashAll(index.layouts), fileGrouping.changes) : null,
  ), () => _toolBrowser(h));

  Widget _toolBrowser(double h) {
    final files = toolFiles.where((file) => matchesPath(file, query)).toList();
    final types = newToolTypes;
    void create() {
      if (types.length == 1) {
        newResource(type: types.first);
      } else {
        pickChoice(
          'New resource in $view',
          '',
          Choices.values(types),
          (type) => newResource(type: type),
        );
      }
    }

    return stack([
      Container(height:_editorHeader,padding:const EdgeInsets.symmetric(horizontal:8,vertical:5),
        child:Row(
        spacing: 4,
        children: [
          Expanded(
            child: searchBox(
              'Search $view',
              query,
              (s) => setState(() {
                query = s;
                fileGrouping.found.clear();
              }),
            ),
          ),
          tool('New in $view', create, icon: ArcaneIcon.plus),
        ],
      )),
      rule(),
      if (files.isNotEmpty && view == 'Procedural')
        groupedFiles(files, math.max(1, h - 66))
      else if (files.isNotEmpty)
        ListView.builder(
          key: ValueKey('files-$view-$query'),
          height: math.max(1, h - 66),
          itemCount: files.length,
          itemExtent: 28,
          itemBuilder: (_, i) {
            final file = files[i];
            return part((file, path == file), () => inset(rowItem(
              file,
              () => _pickToolFile(file),
              active: path == file,
              text:
                  view == 'Entities and loot' ||
                      view == 'Geography' ||
                      view == 'Blocks and mods'
                  ? file.substring(0, file.length - 5)
                  : view == 'Image maps'
                  ? '${loadKey(file)}.${file.split(".").last}'
                  : loadKey(file),
              leading: fileIcon(file),
              tip: file,
            ),x:6,y:0));
          },
        )
      else
        SizedBox(
          height: math.max(1, h - 66),
          child: inset(
            hint(query.isEmpty ? 'Create a resource with +.' : 'No matches.'),
          ),
        ),
      inset(
        label(
          '${files.length} ${files.length == 1 ? 'resource' : 'resources'}',
          muted: true,
          size: 11,
        ),
        x: 7,
        y: 2,
      ),
    ], gap: 0);
  }

  Widget previewTools(double w,{Widget? tabs}) => Container(
    height:_editorHeader,
    color:paint.editor,
    padding:const EdgeInsets.symmetric(horizontal:8,vertical:5),
    child:Row(spacing:4,children:[
      if(!toolListVisible)
        tool('Choose $view resource',()=>panel('Select resource',(w,h)=>toolBrowser(w,h)),
          icon:ArcaneIcon.files,tip:'Browse $view'),
      if(tabs==null) ...[
        fileIcon(path),
        Expanded(child:Tooltip(message:path,child:label(loadKey(path),bold:true,size:12))),
      ] else Expanded(child:tabs),
      if(previewInHeader && w>340) previewConnection(compact:true,maps:view=='Hydrology'),
      if(w>355) tool('References',()=>openResource(path,section:'References'),icon:ArcaneIcon.fileSearch),
      tool('Settings',()=>openResource(path),icon:ArcaneIcon.fileCog,tip:'Edit resource settings'),
      tool('Manage resource',()=>manageResource(false),icon:ArcaneIcon.ellipsis),
      divider(),
      if(previewDetached)
        tool('Dock Preview',()=>dock(previewKey),icon:ArcaneIcon.panelRight)
      else detachTool('Preview'),
    ]),
  );
}
