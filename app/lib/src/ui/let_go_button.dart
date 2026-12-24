/// The way out of a held problem without a solve: press for [kLetGoPress].
///
/// It is there from the first second (the repo's rule: a lock always has a
/// way out). It is slow so that nobody leaves a hard problem by reflex.
library;

import 'package:material_ui/material_ui.dart';

/// Key of the button.
const kLetGoKey = Key('let-go');

/// How long the button must stay pressed.
const kLetGoPress = Duration(seconds: 30);

/// A closed lock; a ring around it fills while a finger is on it.
class LetGoButton extends StatefulWidget {
  /// Creates the button; [onLetGo] runs once the ring is full.
  const new({required this.onLetGo, super.key = kLetGoKey});

  /// Gives the phone back.
  final VoidCallback onLetGo;

  @override
  State<LetGoButton> createState() => _LetGoButtonState();
}

class _LetGoButtonState extends State<LetGoButton>
    with SingleTickerProviderStateMixin {
  // `preserve`: with animations off in Android, Flutter runs the others at a
  // twentieth of their time, and 30 s took 1.5 s (found 2026-12-24).
  late final AnimationController _ring =
      AnimationController(
        vsync: this,
        duration: kLetGoPress,
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) widget.onLetGo();
      });

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  /// The finger is up. After a full press the button is gone by then.
  void _lift(PointerEvent _) {
    if (mounted) _ring.reset();
  }

  // A Listener, not a gesture: a finger that moves a little over 30 s would
  // end a long-press.
  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (_) => _ring.forward(from: 0),
    onPointerUp: _lift,
    onPointerCancel: _lift,
    child: Stack(
      alignment: Alignment.center,
      children: [
        AnimatedBuilder(
          animation: _ring,
          builder: (_, _) => SizedBox.square(
            dimension: 36,
            child: CircularProgressIndicator(value: _ring.value),
          ),
        ),
        const Icon(Icons.lock, semanticLabel: 'Press 30 seconds to leave'),
      ],
    ),
  );
}
