# The phone can coach you

```
The PC coaches first. When it cannot answer, the phone asks Claude on the phone.
When that cannot be reached, it asks the small model there.
The phone never grades, never opens a step and never unlocks anything: only the PC judges.
```

## The app asks the phone

```
kinds      chat and hint only; reveal, run code and grades wait for the PC
PC absent  before the send: nothing is written, the phone answers
queued     taken back only from a relay that claims (heartbeat version 2), by writing claim "phone" first
PC failed  claude_unavailable: a new rid, and the PC does not log the line twice
no engine  the request waits for the PC, as before
failed     the request goes to the PC with the reason shown; the phone is asked once per request
```

## The app checks each text

```
refused   any code, a pattern the user has not named, more than 8000 bytes, nothing
tries     3, then nothing is shown and the request waits for the PC
"reveal"  lifts no rule on the phone
```

## The phone keeps each turn

```
A turn is kept on the phone (coach.phone_turns) and sent as phone_turn, under the same rid, oldest first.
The PC writes it into the chat and the log. It is told, never graded.
A turn whose session has ended stays on the phone and is not sent again.
```
