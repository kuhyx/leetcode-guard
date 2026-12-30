/// A turn the phone answered, until the PC's chat has it.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/src/coach/controller.dart';
import 'package:leetcode_guard/src/coach/phone/kept_turn.dart';
import 'package:leetcode_guard/src/model/coach_relay.dart';
import 'package:leetcode_guard/src/ui/coach_chat_message.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_claude/phone_claude.dart';

/// Spoken for a turn the PC has not heard of yet.
const kWaitsForPcSemantics =
    'The PC hears of this turn when it is back. Running code, grading a step '
    'and reveal wait for the PC.';

/// Spoken for a turn the PC did not take.
const kNotTakenSemantics = 'The PC did not take this turn in.';

/// kuhy's line, the phone's answer and who gave it.
class PhoneTurnRow extends StatelessWidget {
  /// Creates the row for [turn].
  const new(this.turn, {required this.controller, super.key});

  /// The kept turn.
  final KeptTurn turn;

  /// The session controller.
  final CoachController controller;

  Widget _bubble(String role, String text) => MessageBubble(
    ChatMessage.fromJson('m0000', {
      'role': role,
      'kind': turn.kind,
      'text': text,
      'at': turn.at,
    }),
    controller: controller,
  );

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (turn.text != null && !turn.said) _bubble('kuhy', turn.text!),
        _bubble('coach', turn.reply),
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Row(
            children: [
              Flexible(
                child: AnsweredByLabel(
                  turn.by == 'local'
                      ? AnsweredBy.phoneModel
                      : AnsweredBy.phoneClaude,
                  languageCode: 'en',
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                turn.refused ? Icons.sync_problem : Icons.schedule_send,
                size: AppSpacing.md,
                color: muted,
                semanticLabel: turn.refused
                    ? kNotTakenSemantics
                    : kWaitsForPcSemantics,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
