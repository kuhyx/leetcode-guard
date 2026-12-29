/// The LeetCode view's "send this sign-in to the PC" button. No words
/// (textgate): the glyph tells how it went, a long press says why.
library;

import 'dart:async';

import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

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
    final (icon, color, label) = switch ((_why, _sent)) {
      (final why?, _) => (
        Icons.error_outline,
        Theme.of(context).colorScheme.error,
        why,
      ),
      (_, true) => (
        Icons.cloud_done,
        statusColors(context).success,
        'The PC has your sign-in',
      ),
      _ => (Icons.cloud_upload_outlined, null, 'Send sign-in to the PC'),
    };
    return IconButton(
      key: kSignInKey,
      tooltip: label,
      icon: _sending
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, color: color, semanticLabel: label),
      onPressed: _sending ? null : () => unawaited(_send()),
    );
  }
}
