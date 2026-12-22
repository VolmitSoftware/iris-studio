import 'package:iris_studio/region_session.dart';
import 'package:test/test.dart';

void main() {
  void frames(RegionSession session, int count, double milliseconds) {
    for (int i = 0; i < count; i++) {
      session.frame(milliseconds);
    }
  }

  test('a GPU that keeps up stays on the full mesh', () {
    final RegionSession session = RegionSession();
    frames(session, 500, 18);
    expect(session.detail, RegionDetail.full);
  });

  test('single slow frames between fast ones change nothing', () {
    final RegionSession session = RegionSession();
    for (int i = 0; i < 100; i++) {
      session
        ..frame(60)
        ..frame(12)
        ..frame(12);
    }
    expect(session.detail, RegionDetail.full);
  });

  test('slow frames step down to the half mesh, then to software, for good', () {
    final RegionSession session = RegionSession();
    frames(session, 8, 45);
    expect(session.detail, RegionDetail.half);
    frames(session, 8, 45);
    expect(session.detail, RegionDetail.software);
    frames(session, 100, 1);
    expect(session.detail, RegionDetail.software);
  });

  test('two very slow frames are enough for one step', () {
    final RegionSession session = RegionSession();
    frames(session, 2, 400);
    expect(session.detail, RegionDetail.half);
  });

  test('fast frames on the half mesh do not bring the full one back', () {
    final RegionSession session = RegionSession();
    frames(session, 8, 45);
    frames(session, 500, 2);
    expect(session.detail, RegionDetail.half);
  });

  test('one lost context may be replaced, the second ends the GPU view', () {
    final RegionSession session = RegionSession()..lost();
    expect(session.detail, RegionDetail.full);
    session.lost();
    expect(session.detail, RegionDetail.software);
  });

  test('a second broken mesh worker ends the GPU view', () {
    final RegionSession session = RegionSession()..broken();
    expect(session.detail, RegionDetail.full);
    session.broken();
    expect(session.detail, RegionDetail.software);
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
