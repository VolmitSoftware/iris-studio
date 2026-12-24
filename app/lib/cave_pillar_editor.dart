part of 'studio.dart';

extension _PillarEditor on _Studio {
  void _pickPillar(String name, Json form, Object? thickness, void Function(String) pick) => pickChoice(
    name,
    '${form['shape'] ?? CavePillarForm.shape}',
    Choices.values(IrisEnums.CavePillarShape),
    pick,
    art: (Choice shape) => picture(
      pillarPicture(<String, dynamic>{...form, 'shape': shape.key}, thickness, size: 57),
      width: 57,
      height: 57,
      alt: '',
    ),
    artHeight: 64,
  );

  List<Widget> pillarControls(_Fields pillars) {
    final Object? list = pillars.get('forms');
    final List<Json> forms = <Json>[if (list is List) ...list.whereType<Json>()];
    final Object? thickness = pillars.get('thickness');
    final int total = forms.fold<int>(0, (int sum, Json form) => sum + PillarForm(form, thickness).weight);
    return <Widget>[
      caveValue(pillars, 'spacing', CavePillars.spacing, limits: CavePillars.spacingRange),
      caveValue(pillars, 'thickness', CavePillars.thickness, limits: CavePillars.thicknessRange),
      if (forms.isEmpty) ...<Widget>[
        caveValue(pillars, 'flare', CavePillars.flare, limits: CavePillars.flareRange),
        if (pillars.get('vertical') != null) ...<Widget>[
          caveValue(pillars, 'vertical', pillars.get('vertical'), limits: CavePillars.verticalRange),
          tool('Continuous pillars', () => pillars.set('vertical', null)),
        ] else
          tool('Break pillars vertically', () => pillars.set('vertical', 32)),
        pillars.style('style', _smoothNoise, title: 'Pillars'),
      ],
      Row(
        children: [
          Expanded(child: group('Pillar forms')),
          tool(
            'Add pillar form',
            () => _pickPillar('Pillar forms', const <String, dynamic>{}, thickness, (String shape) {
              caveUI.form = forms.length;
              pillars.append('forms', <String, dynamic>{'shape': shape});
            }),
            icon: ArcaneIcon.plus,
          ),
        ],
      ),
      for (int i = 0; i < forms.length; i++) _pillarForm(pillars, forms, i, total, thickness),
      if (forms.isNotEmpty) ...<Widget>[
        caveValue(pillars, 'chance', CavePillars.chance, limits: CavePillars.chanceRange),
        pillars.reference('biome', 'biomes', title: 'Skin'),
        if ('${pillars.get('biome', CavePillars.biome)}'.isNotEmpty) pillars.number('ring', CavePillars.ring),
      ],
    ];
  }

  Widget _pillarForm(_Fields pillars, List<Json> forms, int i, int total, Object? thickness) {
    final Json raw = forms[i];
    final _Fields form = pillars.child('forms').child(i, prefix: 'Form ${i + 1}');
    final PillarForm shape = PillarForm(raw, thickness);
    final String name = words(shape.shape.name.toLowerCase());
    final bool open = caveUI.form == i;
    void change(void Function(List<dynamic> list) write, int next) {
      caveUI.form = open ? next : -1;
      pillars.update((Json d) {
        final List<dynamic> list = d['forms'] as List<dynamic>;
        write(list);
        if (list.isEmpty) d.remove('forms');
      });
    }

    void move(int to) => change((List<dynamic> list) => list.insert(to, list.removeAt(i)), to);
    return stack([
      Row(
        spacing: 6,
        children: [
          _Press(
            'Shape of form ${i + 1}',
            () => _pickPillar('Form ${i + 1}', raw, thickness, (String shape) => form.set('shape', shape)),
            height: 58,
            padding: 0,
            tip: name,
            child: picture(pillarPicture(raw, thickness, size: 57), width: 57, height: 57, alt: name),
          ),
          Expanded(
            child: stack([
              rowItem(
                'Settings of form ${i + 1}',
                () => setState(() => caveUI.form = open ? -1 : i),
                text: name,
                active: open,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    label('${(shape.weight / total * 100).round()}%', size: 12, muted: true),
                    (open ? ArcaneIcon.chevronDown : ArcaneIcon.chevronRight)(size: IconSize.xs),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(child: form.number('weight', CavePillarForm.weight, width: 46)),
                  tool('Move form ${i + 1} up', i == 0 ? null : () => move(i - 1), icon: ArcaneIcon.arrowUp),
                  tool('Move form ${i + 1} down', i + 1 == forms.length ? null : () => move(i + 1), icon: ArcaneIcon.arrowDown),
                  tool(
                    'Duplicate form ${i + 1}',
                    () => change((List<dynamic> list) => list.insert(i + 1, Schemas.copy(list[i])), i + 1),
                    icon: ArcaneIcon.copy,
                  ),
                  tool('Remove form ${i + 1}', () => change((List<dynamic> list) => list.removeAt(i), -1), icon: ArcaneIcon.x),
                ],
              ),
            ], gap: 2),
          ),
        ],
      ),
      if (open)
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 6),
          child: stack([
            inherited(
              form,
              'thickness',
              raw.containsKey('thickness'),
              caveValue(form, 'thickness', thickness ?? CavePillars.thickness, limits: CavePillarForm.thicknessRange, each: true),
            ),
            caveValue(form, 'foot', CavePillarForm.foot, limits: CavePillarForm.footRange, each: true),
            caveValue(form, 'head', CavePillarForm.head, limits: CavePillarForm.headRange, each: true),
            caveValue(form, 'lean', CavePillarForm.lean, limits: CavePillarForm.leanRange, each: true),
            caveValue(form, 'roughness', CavePillarForm.roughness, limits: CavePillarForm.roughnessRange, each: true),
            label('Room height', size: 12, muted: true),
            Row(
              spacing: 7,
              children: [
                Expanded(child: form.number('minHeight', CavePillarForm.minHeight, title: 'Min', width: 31)),
                Expanded(child: form.number('maxHeight', CavePillarForm.maxHeight, title: 'Max', width: 31)),
              ],
            ),
          ], gap: 6),
        ),
    ], gap: 4);
  }

  /// A setting that takes the value of the place around it until it has its own.
  Widget inherited(_Fields owner, String key, bool local, Widget control, {String? from}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 3,
    children: [
      Expanded(child: control),
      if (local)
        tool('Inherit ${owner.name(key)}', () => owner.set(key, null), icon: ArcaneIcon.undo2)
      else
        tool(
          from == null ? '${owner.name(key)} inherited' : '${owner.name(key)} from ${nameOf(from).title}',
          from == null ? null : () => openResource(from),
          icon: ArcaneIcon.cornerDownRight,
        ),
    ],
  );
}
