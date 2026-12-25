import 'package:iris_studio/region_session.dart';
import 'package:test/test.dart';

void main() {
  void frames(RegionPace pace, int count, double milliseconds) {
    for (int i = 0; i < count; i++) {
      pace.frame(milliseconds);
    }
  }

  test('a GPU that keeps up stays on the full mesh', () {
    final RegionPace pace = RegionPace();
    frames(pace, 500, 18);
    expect(pace.detail, RegionDetail.full);
  });

  test('single slow frames between fast ones change nothing', () {
    final RegionPace pace = RegionPace();
    for (int i = 0; i < 100; i++) {
      pace
        ..frame(60)
        ..frame(12)
        ..frame(12);
    }
    expect(pace.detail, RegionDetail.full);
  });

  test('slow frames step down to the half mesh, then to software, for good', () {
    final RegionPace pace = RegionPace();
    frames(pace, 8, 45);
    expect(pace.detail, RegionDetail.half);
    frames(pace, 8, 45);
    expect(pace.detail, RegionDetail.software);
    frames(pace, 500, 1);
    expect(pace.detail, RegionDetail.software);
  });

  test('two very slow frames are enough for one step', () {
    final RegionPace pace = RegionPace();
    frames(pace, 2, 400);
    expect(pace.detail, RegionDetail.half);
  });

  test('a second of fast frames brings the full mesh back', () {
    final RegionPace pace = RegionPace();
    frames(pace, 8, 45);
    frames(pace, 59, 12);
    expect(pace.detail, RegionDetail.half);
    pace.frame(12);
    expect(pace.detail, RegionDetail.full);
  });

  test('frames that are only just in time keep the half mesh', () {
    final RegionPace pace = RegionPace();
    frames(pace, 8, 45);
    for (int i = 0; i < 100; i++) {
      frames(pace, 6, 12);
      pace.frame(28);
    }
    expect(pace.detail, RegionDetail.half);
  });

  test('a full mesh that is slow again comes back later each time', () {
    final RegionPace pace = RegionPace();
    frames(pace, 8, 45);
    frames(pace, 60, 12);
    frames(pace, 8, 45);
    expect(pace.detail, RegionDetail.half);
    frames(pace, 239, 12);
    expect(pace.detail, RegionDetail.half);
    pace.frame(12);
    expect(pace.detail, RegionDetail.full);
  });

  test('one lost context may be replaced, the second ends the GPU view', () {
    final RegionSession session = RegionSession()..lost();
    expect(session.over, isFalse);
    session.lost();
    expect(session.over, isTrue);
  });

  test('a second broken mesh worker ends the GPU view', () {
    final RegionSession session = RegionSession()..broken();
    expect(session.over, isFalse);
    session.broken();
    expect(session.over, isTrue);
  });

  group('memory', () {
    test('the views used longest ago give way first', () {
      final RegionMemory<String> memory = RegionMemory<String>(limit: 100);
      expect(memory.use('a', 40), isEmpty);
      expect(memory.use('b', 40), isEmpty);
      expect(memory.use('a', 40), isEmpty);
      expect(memory.use('c', 40), <String>['b']);
      expect(memory.total, 80);
    });

    test('the view in use stays, however large it is', () {
      final RegionMemory<String> memory = RegionMemory<String>(limit: 100);
      memory
        ..use('a', 30)
        ..use('b', 30);
      expect(memory.use('c', 500), <String>['a', 'b']);
      expect(memory.use('c', 600), isEmpty);
      expect(memory.total, 600);
    });

    test('a closed view gives its share back', () {
      final RegionMemory<String> memory = RegionMemory<String>(limit: 100);
      memory
        ..use('a', 90)
        ..release('a');
      expect(memory.total, 0);
      expect(memory.use('b', 90), isEmpty);
    });
  });
}
