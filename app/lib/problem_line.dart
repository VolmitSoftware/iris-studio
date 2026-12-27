part of 'studio.dart';

/// What Iris said of [source], and what it named there itself.
typedef _Refusal = ({String text, NoiseProblem? problem, Pack source});

extension _ProblemLine on _Studio {
  Widget failure(String text) => ArcaneAlert.error(
    variant: AlertStyle.accent,
    title: _failed,
    icon: ArcaneIcon.octagonAlert(),
    message: readable(text),
  );

  /// Why a view shows nothing. Each problem of the pack opens where it is. In a small [room] the problems scroll.
  Widget problemLine(String text, NoiseProblem? problem, {double? room, String failed = _failed}) {
    // The pack of a wizard is not the one that is open.
    if (history == null || draft != null) return failure(text);
    final List<IssueGroup> issues = told((text: text, problem: problem, source: pack));
    final Widget rows = stack(<Widget>[
      for (final IssueGroup issue in issues.take(5))
        issue.files.isEmpty ? label(sentence(issue.text), wrap: true, selectable: true, size: 12) : issueRow(issue),
      if (issues.length > 5) hint('${issues.length - 5} more'),
    ], gap: 2);
    final Widget child = room == null ? rows : ArcaneScrollArea(maxHeight: math.max(1, room - _panelFrame), child: rows);
    if (problem?.limit == true) {
      return ArcaneAlert.info(variant: AlertStyle.accent, title: _unseen, icon: ArcaneIcon.info(), child: child);
    }
    return ArcaneAlert.error(
      variant: AlertStyle.accent,
      title: issues.any((IssueGroup issue) => issue.files.isNotEmpty) ? 'Iris cannot use this pack' : failed,
      icon: ArcaneIcon.octagonAlert(),
      action: this.issues.errors == 0 ? null : action('Project issues', reviewIssues),
      child: child,
    );
  }

  static const String _failed = 'Preview failed', _unseen = 'No preview';

  /// What a panel has around its problems: its padding, the title and the button.
  static const double _panelFrame = 78;

  /// The room for [problemLine] over a picture, which keeps at least half of [height].
  double problemHeight(String text, NoiseProblem? problem, double height) {
    if (history == null || draft != null) return height / 2;
    final List<IssueGroup> issues = told((text: text, problem: problem, source: pack));
    double rows = issues.length > 5 ? 17 : 0;
    for (final IssueGroup issue in issues.take(5)) {
      // A sentence wraps after some forty letters in the narrowest view.
      rows += issue.files.isEmpty ? 2 + 15 * (issue.text.length / 40).ceil() : _issueRow;
    }
    return math.min(height / 2, _panelFrame + rows);
  }

  /// Keeps what [view] heard from Iris about [source]: what is wrong with it, or nothing. A limit of the preview is not wrong.
  void heard(String view, Pack source, [String? text, NoiseProblem? problem]) {
    // Wizards, trials and comparisons have a pack of their own.
    if (history == null || !identical(source.files, pack.files)) return;
    final _Refusal? next = text == null || text.isEmpty || problem?.limit == true ? null : (text: text, problem: problem, source: source);
    if (_refusals[view] == next) return;
    next == null ? _refusals.remove(view) : _refusals[view] = next;
    scheduleMicrotask(refresh);
  }

  /// Until [session] has its answer, the one before holds.
  void heardRegion(String view, LiveRegion session) {
    if (session.error != null || session.ready) heard(view, session.input!.pack, session.error, session.problem);
  }

  /// What Iris has against the pack and the checks do not know.
  List<IssueGroup> get engineIssues {
    final Set<String> issues = <String>{
      for (final _Refusal refusal in _refusals.values)
        for (final IssueGroup issue in told(refusal))
          if (!index.errorGroups.contains(issue)) ...issue.issues,
    };
    return groupIssues(issues, index.placeOf, error: true);
  }

  /// The issues in what Iris said, as the checks name them. Those that an edit may have mended are gone.
  List<IssueGroup> told(_Refusal refusal) {
    if (!identical(_toldIn, index)) _told.clear();
    _toldIn = index;
    return _told[refusal] ??= () {
      final (:String text, :NoiseProblem? problem, :Pack source) = refusal;
      final Set<IssueGroup> known = <IssueGroup>{};
      final Set<String> others = <String>{};
      for (final String line in problem == null ? text.split('\n') : <String>[text]) {
        final String issue = problem != null && pack.files.containsKey(problem.file)
            ? index.issueAt((file: problem.file, trail: problem.trail), problem.message)
            : index.engineIssue(line);
        if (!_holds(issue, source)) continue;
        final List<IssueGroup> checks = index.knownAs(issue);
        checks.isEmpty ? others.add(issue) : known.addAll(checks);
      }
      return <IssueGroup>[...known, ...groupIssues(others, index.placeOf, error: true)];
    }();
  }

  /// Whether nothing that [issue] can come from has changed since [source].
  bool _holds(String issue, Pack source) {
    if (identical(source.files, pack.files)) return true;
    final SettingLocation? at = index.placeOf(issue);
    return at != null && index.dependencies(at.file).every((String file) => identical(source.files[file], pack.files[file]));
  }
}
