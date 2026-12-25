import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_model.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'lock_rig.dart';

/// More problems than the pool resolution confirmed before the window.
PoolResolution longPool() => PoolResolution(
  problems: [
    for (var n = 0; n < 30; n++)
      Problem(
        slug: 'p$n',
        difficulty: 'Easy',
        acceptance: 50,
        number: '$n',
        title: 'T $n',
      ),
  ],
  source: PoolSource.cache,
  notes: [],
);

/// A demo lock that shows the theory card.
Future<Rig> theory() async {
  final rig = Rig(kind: RunKind.demo, environment: {demoPhaseEnv: 'theory'});
  await rig.arm();
  await rig.poll([]);
  expect(rig.session.released, isFalse);
  return rig;
}

void main() {
  test('a scrolled-to row solved on LeetCode leaves the list', () async {
    catchLog();
    final rig = Rig(
      pool: longPool(),
      other: (variables) => variables['titleSlug'] == 'p15'
          ? const Answer(
              data: {
                'question': {'status': 'ac'},
              },
            )
          : null,
    );
    await rig.arm();
    await rig.poll(['old']);
    rig.session.onReveal(24);
    await settle();
    final slugs = [for (final row in rig.session.model.problems) row.slug];
    expect(slugs, contains('p16'));
    expect(slugs, isNot(contains('p15')));
    expect(rig.charges, isEmpty);
    await rig.session.close();
  });

  test('a tutor that did not open marks the theory button', () async {
    catchLog();
    final rig = await theory();
    final button = rig.session.model.screen.card!.button;
    expect(button, isNot(Glyph.noEntry));
    rig.session.learnUnavailable('no tutor');
    expect(rig.session.model.screen.card!.button, Glyph.noEntry);
    await rig.poll([]);
    expect(rig.session.model.screen.card!.button, Glyph.noEntry);
    await rig.session.close();
  });

  test('the mark goes once the card shows something else', () async {
    catchLog();
    final rig = await theory();
    final session = rig.session;
    final button = session.model.screen.card!.button;
    ViewModel build(ModelBuilder models) => models.build(
      session.decision(),
      session.ledger,
      session.lastProbe,
      showEscape: false,
    );
    final models = ModelBuilder(rig.deps, session.phases)
      ..refuseLearn(const PhaseScreen(unit: 'another'));
    expect(build(models).screen.card!.button, button);
    // And stays gone.
    expect(build(models).screen.card!.button, button);
    await session.close();
  });

  test('the bell paints the study strip as it starts and ends', () async {
    catchLog();
    final rig = Rig();
    await rig.arm();
    await rig.poll(['old']);
    int strips() => rig.study.calls.where((c) => c == 'strip').length;
    final before = strips();
    rig.session.nudges.ring();
    expect(rig.session.verifying, isTrue);
    expect(strips(), before + 1);
    await rig.later.pass(const Duration(seconds: 10));
    await settle();
    expect(rig.session.verifying, isFalse);
    expect(strips(), greaterThan(before + 1));
    await rig.session.close();
  });
}
