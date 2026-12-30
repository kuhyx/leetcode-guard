/// The LeetCode view's "send this sign-in to the PC" button. No words
/// (textgate): the glyph tells how it went, a long press says why.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Spoken only: after the sign-in went over.
const kSentSemantics = 'The PC has your sign-in';

/// Spoken only: before it did.
const kSendSemantics = 'Send sign-in to the PC';

/// Key of the button.
const kSignInKey = Key('leetcode-sign-in');

/// Sends the sign-in; null once the PC saved it, else why it did not.
typedef SignIn = Future<String?> Function();

/// The button: ready, sending, saved or failed (tap again to retry).
class SignInButton extends StatefulWidget {
  /// Creates the button over [signIn].
  const new({required this.signIn, super.key});

  /// Sends the sign-in.
  final SignIn signIn;

  @override
  State<SignInButton> createState() => _SignInButtonState();
}

class _SignInButtonState extends State<SignInButton> {
  bool _sending = false;
  bool _sent = false;
  String? _why;

  Future<void> _send() async {
    setState(() => _sending = true);
    final why = await widget.signIn();
    if (!mounted) return;
    setState(() {
      _sending = false;
      _sent = why == null;
      _why = why;
    });
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color, semantics) = switch ((_why, _sent)) {
      (final why?, _) => (
        Icons.error_outline,
        Theme.of(context).colorScheme.error,
        why,
      ),
      (_, true) => (
        Icons.cloud_done,
        statusColors(context).success,
        kSentSemantics,
      ),
      _ => (Icons.cloud_upload_outlined, null, kSendSemantics),
    };
    return AppTip(
      word: _why ?? (_sent ? 'Sent' : 'Send'),
      demo: AppDemo.send,
      child: IconButton(
        key: kSignInKey,
        icon: _sending
            ? const AppProgress.small()
            : Icon(icon, color: color, semanticLabel: semantics),
        onPressed: _sending ? null : () => unawaited(_send()),
      ),
    );
  }
}
