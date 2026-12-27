/// The coach on the device, on an Android phone.
library;

import 'dart:io';

import 'package:leetcode_guard/src/coach/phone/phone_coach.dart';
import 'package:leetcode_guard/src/coach/phone/phone_engines.dart';
import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';

/// The phone's coach; null on any other system.
PhoneFallback? openPhone() =>
    Platform.isAndroid ? PhoneCoach(PhoneClaudeEngines()) : null;
