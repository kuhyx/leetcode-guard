part of 'controller.dart';

/// The way past a PC that cannot answer (`DOCS-coach-phone.md`): a request
/// runs on one side only, and a turn the phone answered is told to the PC
/// later, under the same rid. Nothing here grades: the PC does.
extension CoachPhone on CoachController {
  bool get _pcGone => switch (presence) {
    CoachPresence.pcOffline ||
    CoachPresence.relayDown ||
    CoachPresence.unreachable => true,
    CoachPresence.checking || CoachPresence.online => false,
  };

  // From version 2 on the relay claims a request before it runs it.
  bool get _claims => (heartbeat?.version ?? 1) >= 2;

  Future<bool> _phoneCan(PendingRequest p) async {
    final fallback = phone;
    final text = p.body['text'];
    if (fallback == null ||
        p.asked ||
        !phoneKinds.contains(p.kind) ||
        p.body['session'] != sid ||
        (text is String && text.trim() == 'reveal')) {
      return false;
    }
    try {
      return await fallback.ready();
    } on PhoneFailed catch (e) {
      // Said under the queued request: what kuhy can do about it.
      p.note = e.message;
      return false;
    }
  }

  /// Hands [p], which the PC cannot have, to the phone; false when it may
  /// not.
  Future<bool> _tryPhone(PendingRequest p) async {
    if (!await _phoneCan(p)) return false;
    if (identical(pending, p)) unawaited(_askPhone(p));
    return true;
  }

  /// Takes a request that waits for an absent PC back from the database.
  Future<void> _takeBack() async {
    final p = pending;
    if (p == null ||
        p.moving ||
        !p.mayBeThere ||
        p.phase == RequestPhase.phone ||
        presence != CoachPresence.pcOffline ||
        !_claims) {
      return;
    }
    p.moving = true;
    try {
      if (!await _phoneCan(p)) return;
      // Kept before the write: its answer can be lost.
      p.claim = true;
      await _saveOutbox(p, sent: true);
      if (!await transport.withdraw(p.rid)) {
        p.claim = false;
        await _saveOutbox(p, sent: true);
      } else if (identical(pending, p)) {
        unawaited(_askPhone(p));
      }
    } on CoachUnavailable catch (e) {
      _setOutage(e);
    } finally {
      p.moving = false;
    }
  }

  /// The PC ran [p] and had no Claude and no model: asks the phone under a
  /// new rid; false when it may not.
  Future<bool> _phoneInstead(PendingRequest p, RelayResult failed) async {
    final next = PendingRequest(
      _ulid.next(),
      p.kind,
      p.body,
      sentAt: now(),
      said: true,
    );
    if (!await _phoneCan(next) || !identical(pending, p)) return false;
    pending = next..phase = RequestPhase.phone;
    await _saveOutbox(null);
    await _sync();
    unawaited(_askPhone(next, pcFailure: failed));
    return true;
  }

  Future<void> _askPhone(PendingRequest p, {RelayResult? pcFailure}) async {
    p
      ..asked = true
      ..phase = RequestPhase.phone;
    _changed();
    await _saveOutbox(p, sent: p.mayBeThere);
    try {
      final reply = await phone!.answer(_question(p));
      if (!identical(pending, p)) return;
      final text = p.body['text'];
      phoneTurns.add(
        KeptTurn(
          rid: p.rid,
          session: '${p.body['session']}',
          kind: p.kind,
          by: reply.by,
          at: now().millisecondsSinceEpoch,
          reply: reply.text,
          text: text is String ? text : null,
          said: p.said,
        ),
      );
      // The turn first: a kill in between must not lose it.
      await _saveTurns();
      pending = null;
      await _saveOutbox(null);
      _cooldownUntil = now().add(kCooldown);
    } on PhoneFailed catch (e) {
      if (!identical(pending, p)) return;
      if (pcFailure != null) {
        pending = null;
        failure = RelayFailure(p.kind, p.body, pcFailure);
      } else {
        p
          ..note = e.message
          ..phase = RequestPhase.notSent
          // Whoever handed it over is done with it.
          ..moving = false;
        await _submit(p);
      }
    }
    _changed();
  }

  PhoneQuestion _question(PendingRequest p) {
    final session = state?.session;
    final text = p.body['text'];
    return PhoneQuestion(
      id: p.rid,
      kind: p.kind,
      slug: session?.slug ?? '',
      title: session?.title ?? '',
      text: text is String ? text : '',
      steps: [
        for (final s in state?.steps ?? const <CoachStep>[])
          '${s.n}. ${s.name}: ${s.status.name}',
      ].join('\n'),
      lines: [
        for (final m in messages)
          if (m.role == 'kuhy' || m.role == 'coach')
            (role: m.role, text: m.text),
        for (final turn in phoneTurns)
          if (turn.session == sid) ...[
            if (turn.text != null && !turn.said)
              (role: 'kuhy', text: turn.text!),
            (role: 'coach', text: turn.reply),
          ],
      ],
    );
  }

  /// Tells the PC the oldest turn it does not know yet.
  Future<void> _handOver() async {
    // A tick and a refresh can both beat: one hand-over at a time.
    final held = _holdUntil;
    if (_handing || (held != null && now().isBefore(held))) return;
    _handing = true;
    try {
      await _handOldest();
    } finally {
      _handing = false;
    }
  }

  Future<void> _handOldest() async {
    final at = phoneTurns.indexWhere((t) => !t.refused);
    if (at < 0 || presence != CoachPresence.online || !_claims) return;
    final turn = phoneTurns[at];
    try {
      var r = await transport.result(turn.rid);
      if (r == null) {
        // Sent a moment ago: only wait for the result.
        final since = _handedAt;
        if (_handed == turn.rid &&
            since != null &&
            now().isBefore(since.add(kStallAfter))) {
          return;
        }
        // False: the PC has it already.
        if (!await transport.withdraw(turn.rid)) return;
        final dev = _dev ??= await devices.deviceId();
        r = await transport.submit(turn.rid, {
          'kind': 'phone_turn',
          'dev': dev,
          'body': turn.body,
        }, over: true);
        _handed = turn.rid;
        _handedAt = now();
      }
      if (r != null) await _took(turn.rid, r);
    } on CoachUnavailable catch (e) {
      if (e.outage == CoachOutage.rejected) {
        await _took(turn.rid, CoachController.refused(e.message));
      } else {
        _setOutage(e);
      }
    }
  }

  Future<void> _took(String rid, RelayResult r) async {
    final at = phoneTurns.indexWhere((t) => t.rid == rid);
    if (at < 0) return;
    final turn = phoneTurns[at];
    if (r.ok) {
      phoneTurns.removeAt(at);
      await _sync();
    } else if (r.code == 'not_live' || r.code == 'bad_request') {
      // Its session is over, or the PC cannot read it: shown, never resent.
      phoneTurns[at] = turn.copyWith(refused: true);
    } else {
      // The relay's answer to a rid is final: ask again under a new one.
      phoneTurns[at] = turn.copyWith(rid: _ulid.next());
      // A fault of the PC's is not asked again on the next beat.
      if (r.code != 'rate_limited') _holdUntil = now().add(kStallAfter);
    }
    await _saveTurns();
    _changed();
  }
}
