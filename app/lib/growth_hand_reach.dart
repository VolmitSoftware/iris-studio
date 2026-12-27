part of 'recipes.dart';

const _Vector _down = _Vector(0, -1, 0);

/// How far the lowest fingertip sinks into the block it rests on.
const double _sunk = .3;

/// By how many degrees at a time a finger looks for the ground, and how far it bends for that.
const double _bendStep = 5, _mostBentDown = 45, _mostBentUp = 90;

/// A hand whose fingertips rest on the ground when its pose asks for that and it grows up from there.
_Skeleton _handOn(_HandForm form, _Joint base) =>
    form.isPlanted && base.ahead.y > .5 ? _plantedHand(form, base) : _Skeleton(form, base);

/// The last elbow turns until a fingertip is on the ground, or the wrist where that elbow is below it. Then the other digits bend down to it.
_Skeleton _plantedHand(_HandForm form, _Joint base) {
  final int elbows = form.elbows.length;
  final bool isElbowOut = elbows > 0 && form.buried < elbows / (elbows + 1);
  _Skeleton turned(double degrees) => _Skeleton(form, base, (
    axis: null,
    turn: 0,
    kept: 0,
    elbow: isElbowOut ? degrees : 0,
    wrist: isElbowOut ? -degrees : degrees,
  ));
  final double level = base.at.dot(_down) + _sunk;
  double low = -50, high = 70;
  for (int halving = 0; halving < 12; halving++) {
    final double middle = (low + high) / 2;
    if (turned(middle).farthestFinger(_down) < level) {
      low = middle;
    } else {
      high = middle;
    }
  }
  _Skeleton hand = turned(high);
  for (int digit = 0; digit <= form.fingers; digit++) {
    if (hand.digits[digit] != null) hand = _rested(hand, digit, level);
  }
  return hand;
}

/// With one digit bent until it ends at the [level], as far as it gets.
_Skeleton _rested(_Skeleton hand, int digit, double level) {
  bool isShort(_Skeleton hand) => hand.digits[digit]!.farthest(_down) < level;
  _Skeleton bent(double degrees) => _Skeleton.regrown(hand, hand.form.bent(digit, degrees));
  final bool isAbove = isShort(hand);
  final double step = isAbove ? _bendStep : -_bendStep, most = isAbove ? _mostBentDown : _mostBentUp;
  double passed = 0;
  while (passed.abs() < most && isShort(bent(passed + step)) == isAbove) {
    passed += step;
  }
  if (passed.abs() >= most) return bent(passed);
  double reached = passed + step;
  for (int halving = 0; halving < 4; halving++) {
    final double middle = (passed + reached) / 2;
    if (isShort(bent(middle)) == isAbove) {
      passed = middle;
    } else {
      reached = middle;
    }
  }
  return bent(reached);
}

/// Two hands that meet over a spot. Their arms start [apart] blocks from each other, or as far as suits them.
List<_Skeleton> _pairOfHands(_HandForm one, _HandForm other, _Joint base, String how, double gap, double? apart) {
  final _Vector across = base.ahead.cross(base.palm);
  final _HalfPair half = _HalfPair(one, base, across, how, gap, apart);
  final _HalfPair otherHalf = _HalfPair(other, base, across.times(-1), how, gap, apart);
  if (apart != null && (how == 'TIPS' || how == 'EDGES')) {
    final double level = math.max(half.height, otherHalf.height) * .8 + math.min(half.height, otherHalf.height) * .2;
    final _Bent bent = half.between(level), otherBent = otherHalf.between(level);
    // What one cannot reach the other meets.
    final double met = (half.heightOf(bent.hand) + otherHalf.heightOf(otherBent.hand)) / 2;
    final _Skeleton first = half.leveled(bent, met), second = otherHalf.leveled(otherBent, met);
    // Where one arm reaches further, the fingertips meet nearer to the other one, so that both start equally far from the spot.
    final double off = (first.arm[0].at.dot(across) + second.arm[0].at.dot(across)) / 2 - base.at.dot(across);
    final _Vector back = across.times(-off);
    return <_Skeleton>[first.movedBy(back), second.movedBy(back)];
  }
  final _Skeleton first = half.placed(null);
  final double? level = switch (how) {
    'TIPS' => first.firstTip.dot(base.ahead),
    'EDGES' => first.middleKnuckle.dot(base.ahead),
    'PALMS' || 'CROSSED' || 'NONE' || _ => null,
  };
  return <_Skeleton>[first, otherHalf.placed(level)];
}

/// A hand with the degrees its arm turns at the foot and at the last elbow.
typedef _Bent = ({double turn, double elbow, _Skeleton hand});

/// One hand of a pair, with the way [to] the other one.
class _HalfPair {
  final _HandForm form;
  final _Joint base;
  final _Vector to;
  final String how;
  final double gap;
  final double? apart;
  const _HalfPair(this.form, this.base, this.to, this.how, this.gap, this.apart);

  /// [level] is how high the other hand is that this one has to be level with.
  _Skeleton placed(double? level) {
    final double? apart = this.apart;
    final double turn = level != null
        ? _best(-40, 50, (_Skeleton hand) => heightOf(hand) - level)
        : apart != null
        ? _best(-40, 70, (_Skeleton hand) => _reached(hand) - (apart - gap) / 2)
        : switch (how) {
            'PALMS' => 14,
            'EDGES' => 10,
            'CROSSED' => 24,
            'TIPS' || 'NONE' || _ => 0,
          };
    return _set(_turned(turn));
  }

  _Skeleton _set(_Skeleton hand) {
    final double forward = how == 'CROSSED'
        // One arm passes in front of the other.
        ? to.dot(base.ahead.cross(base.palm)) * form.size * .1 * form.thickness
        : base.at.dot(base.palm) - _mark(hand).dot(base.palm);
    return hand.movedBy(to.times(-_reached(hand) - gap / 2) + base.palm.times(forward));
  }

  /// How high it is as its pose has it.
  double get height => heightOf(_turned(0));
  double heightOf(_Skeleton hand) => _mark(hand).dot(base.ahead);

  /// As high as [level], turned on at the foot from how it is [bent].
  _Skeleton leveled(_Bent bent, double level) {
    if ((heightOf(bent.hand) - level).abs() <= .1) return _set(bent.hand);
    final double turn = _best(
      bent.turn - 12,
      bent.turn + 12,
      (_Skeleton hand) => heightOf(hand) - level,
      elbow: bent.elbow,
    );
    return _set(_turned(turn, bent.elbow));
  }

  /// Turned at the foot and at the last elbow so that it is as high as [level] and reaches the middle between the arms, or nearly.
  _Bent between(double level) {
    final double reach = (apart! - gap) / 2;
    (double, double) miss(_Skeleton hand) => (_reached(hand) - reach, heightOf(hand) - level);
    double turn = 0, elbow = 0;
    _Skeleton best = _turned(turn);
    (double, double) least = miss(best);
    for (int round = 0; round < 6 && _sum(least) > .1; round++) {
      final (double far, double high) = least;
      final (double farTurned, double highTurned) = miss(_turned(turn + 1, elbow));
      final (double farBent, double highBent) = miss(_turned(turn, elbow + 1));
      final double a = farTurned - far,
          b = farBent - far,
          c = highTurned - high,
          d = highBent - high,
          area = a * d - b * c;
      if (area.abs() < 1e-6) break;
      final double moreTurn = ((b * high - d * far) / area).clamp(-30, 30).toDouble();
      final double moreElbow = ((c * far - a * high) / area).clamp(-30, 30).toDouble();
      bool isNearer = false;
      for (double share = 1; share > .1 && !isNearer; share /= 2) {
        final double nextTurn = (turn + moreTurn * share).clamp(-40, 60).toDouble();
        final double nextElbow = (elbow + moreElbow * share).clamp(-80, 80).toDouble();
        final _Skeleton next = _turned(nextTurn, nextElbow);
        final (double, double) left = miss(next);
        isNearer = _sum(left) < _sum(least);
        if (isNearer) (turn, elbow, best, least) = (nextTurn, nextElbow, next, left);
      }
      if (!isNearer) break;
    }
    return (turn: turn, elbow: elbow, hand: best);
  }

  static double _sum((double, double) miss) => miss.$1.abs() + miss.$2.abs();

  _Skeleton _turned(double degrees, [double elbow = 0]) {
    final _Vector palm = how == 'PALMS' || how == 'TIPS' ? to : base.palm;
    final _Joint right = _Joint.of(base.at, base.ahead, palm, isRight: true);
    final _HandForm own = switch (how) {
      'PALMS' => form.turnedTo(isRight: right.side.dot(base.palm) < 0),
      'CROSSED' => form.turnedTo(isRight: right.side.dot(to) > 0),
      // The edges without thumbs touch, whichever way the forearms turned the hands.
      'EDGES' => form.turnedTo(isRight: _Skeleton(form.turnedTo(isRight: true), right).wrist.side.dot(to) < 0),
      'TIPS' || 'NONE' || _ => form,
    };
    return _Skeleton(own, _Joint.of(base.at, base.ahead, palm, isRight: own.isRight), (
      axis: base.ahead.cross(to),
      turn: degrees,
      kept: how == 'CROSSED' ? 0 : 1,
      elbow: elbow,
      wrist: -elbow,
    ));
  }

  /// What of it has to be level with the other hand.
  _Vector _mark(_Skeleton hand) => how == 'TIPS' ? hand.firstTip : hand.middleKnuckle;

  /// How far it reaches toward the other hand from where its arm starts.
  double _reached(_Skeleton hand) =>
      switch (how) {
        // The block the tip lies in reaches half a block further, and a crooked hand may have another finger in front.
        'TIPS' => math.max(hand.firstTip.dot(to) + .5, hand.farthestFinger(to)),
        'CROSSED' => hand.arm[((hand.arm.length - 1) * .82).floor()].at.dot(to),
        'PALMS' || 'EDGES' || 'NONE' || _ => hand.farthestFinger(to),
      } -
      base.at.dot(to);

  /// The turn that misses the least, searched ever finer.
  double _best(double low, double high, double Function(_Skeleton hand) miss, {double elbow = 0}) {
    double best = 0, least = double.infinity, from = low, to = high;
    for (double step = (high - low) / 12; step > .2; step /= 6) {
      for (double turn = from; turn <= to; turn += step) {
        final double here = miss(_turned(turn, elbow)).abs();
        if (here < least) {
          least = here;
          best = turn;
        }
      }
      from = best - step / 2;
      to = best + step / 2;
    }
    return best;
  }
}
