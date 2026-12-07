# A held card can stall the lock

kuhy hit a stuck lock on 2026-12-07.

## One card stalled the stack-queue unit

The lock showed `stack-queue` with all 25 cards done.

But the tutor held the unit back.

One card had no `review` yet.

kuhy had put a `flag` on it as a bad card.

The `review` queue skips a card with a `flag`.

So kuhy could not clear it, and the unit could not end.

The lock button sent kuhy to a page with no work on it.

## The tutor writes a file of held cards

The tutor now writes `module_held.json` next to its log.

This block shows its shape:

```json
{"version": 1,
 "subjects": {"<subject>": {"<module>": {
   "untaught": [], "unreviewed": [], "flagged": []}}}}
```

Each list holds the names of cards.

The tutor puts each card name in one list at most.

The file leaves out a module that holds no card.

## The lock reads the file but does not trust it

`_tutor_held.read_held` reads the file.

The file has no seal, so the lock does not trust it.

So no code that sets a charge or a lock may read it.

`test_display_only_imports.py` checks that rule.

The signed `module_state.json` rows still say when a unit ends.

A lost or bad file leaves the card as it was.

## The card shows what holds the unit

The card shows the count of cards with no `review` as `↻ N`.

It shows the count of cards with a `flag` as `⚑ N`.

The button picks the first step that frees the module.

A card not yet taught sends the `▶` button to `/learn/<subject>/<module>`.

Else a card with no `review` sends the `↻` button to `/review/<subject>/<module>`.

Else a card with a `flag` sends the `⚑` button to `/edit/<subject>/<card>`.

The tutor owns the `/edit` route.

The phone app and the MCP get `cards_unreviewed` and `cards_flagged` too.
