/// No coach on the device here (the desktop's web app).
library;

import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';

/// Null: the PC is the only coach.
PhoneFallback? openPhone() => null;
