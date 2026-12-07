# The gate sorts a lost link into three kinds

The gate tells three kinds of fault from each other.
Some kinds need the lock to lift, and some need it to stay shut.

- **LeetCode has a fault, but your link to the web still works.**
  - The gate lifts the lock on its own, and it tells you why.
  - It writes an `ERROR` line to the log.
  - You did not cause the fault, and you need not fix it.
- **Your PC has no link to the web.**
  - The lock keeps you out.
  - After about 5 minutes, it shows a **form** that you must fill in.
  - That form asks what went wrong with the `network`.
  - Your note in the form frees the day.
  - The form does not spend a use of the way out.
  - So a week of bad web links cannot drain the way out.
  - The way out serves the days when you could not face the work.
  - Each new case makes the wait twice as long, up to 30 minutes.
- **All else works, but the PC cannot reach `leetcode.com`.**
  - The gate treats this case like the one just above.
  - That shuts the one-line `/etc/hosts` way past the lock.

That last case stops the cheap `local` blocks.
A line in `/etc/hosts` or a rule in `Pi-hole` makes such a block.
It stops each trick that points the name at `loopback` or a `private` IP.

**This check has a hole.**
The gate cannot tell a block at your router from a real LeetCode fault.
Some shared web links show a sign in page first.
Such a page may have a `public` IP.
Then the gate cannot tell it from a fault.
Both of these make the gate free the day.
The gate logs each call in loud terms.
This makes that trick cost more, but it does not block it.
