/// Claude on the phone and its small model, through `phone_claude`.
library;

import 'package:leetcode_guard/src/coach/phone/phone_coach.dart';
import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';
import 'package:phone_claude/phone_claude.dart';

/// What to do, for the codes that kuhy can do something about.
const Map<String, String> _whys = {
  PhoneClaudeException.notInstalled: 'Claude is not set up on the phone',
  PhoneClaudeException.disconnected: 'The Claude app on the phone stopped',
  PhoneClaudeException.timeout: 'The phone took too long',
  PhoneClaudeException.cancelled: 'The phone stopped',
  'not_set_up': 'Claude is not set up on the phone: finish it in claude-phone',
  'not_logged_in': 'Claude on the phone is logged out: log in in claude-phone',
  'no_local_model':
      'The phone has no small model yet: download it in claude-phone',
  'offline': 'The phone has no network: connect it',
  'busy_update': 'claude-phone is updating: try again in a minute',
  'limit': 'Claude has no quota now',
};

/// Why the phone gave nothing, in words for kuhy.
String phoneFailure(PhoneClaudeException e) {
  final until = e.resetsAt?.toLocal();
  String two(int n) => '$n'.padLeft(2, '0');
  final why = until != null
      ? 'Claude has no quota until ${two(until.hour)}:${two(until.minute)}'
      : _whys[e.code] ?? 'The phone could not answer (${e.code})';
  return '$why. It waits for the PC.';
}

/// [PhoneEngines] on a real phone.
class PhoneClaudeEngines implements PhoneEngines {
  @override
  Future<bool> ready() async {
    final PhoneStatus status;
    try {
      status = await PhoneClaude.instance.status();
    } on PhoneClaudeException catch (e) {
      if (e.code == PhoneClaudeException.notInstalled) return false;
      throw PhoneFailed(phoneFailure(e));
    }
    if (status.canAnswer()) return true;
    final code = status.claude != 'ready' ? status.claude : 'offline';
    throw PhoneFailed(phoneFailure(PhoneClaudeException(code)));
  }

  @override
  Future<void> cancel(String id) async {
    await PhoneClaude.instance.cancel(id);
  }

  @override
  Future<PhoneReply> ask(PhonePrompt prompt, {required String id}) async {
    try {
      final answer = await PhoneClaude.instance.ask(
        PhoneAsk(
          id: id,
          system: prompt.system,
          prompt: prompt.prompt,
          local: PhoneLocal(
            system: prompt.localSystem,
            prompt: prompt.localPrompt,
          ),
        ),
      );
      final by = answer.engine == 'local' ? 'local' : 'claude';
      return (text: answer.text, by: by);
    } on PhoneClaudeException catch (e) {
      throw PhoneFailed(phoneFailure(e));
    }
  }
}
