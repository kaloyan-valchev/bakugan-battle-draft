# Bakugan Battle (Draft)

A turn-based Bakugan battle game built with Rails, based on the anime rules of New Vestroia and Gundalian Invaders (where the anime is unclear, the rules are our own). This is a first draft: the rules engine and the database layer are in place, and the screens are not built yet.

This is a complete Rails 8.1 project (Postgres, Devise, Codespaces devcontainer), started from the course skeleton with the bulletin-board assignment's code removed. `LICENSE.txt` is the course skeleton's license; keep it.

## Running it

In a Codespace, the database is already running and `bin/setup` runs automatically, which also applies the migrations.

```
bin/rails db:seed                          # two sample Bakugan (8 abilities each) and two Gate Cards
bin/rails runner script/demo_round.rb      # plays one whole round, computer vs computer, through the database
ruby engine_tests/run_all.rb               # the rules-engine tests (plain Ruby, no Rails needed)
```

`script/demo_round.rb` prints the move log, then reloads the round from its saved moves to confirm it rebuilds the same result. If anything fails, copy the error message; it shows which part needs fixing.

## What has been tested

- **The rules engine** (`lib/bakugan_engine/`): 164 tests pass, including 100+ randomized computer-vs-computer battles and replaying battles from a seed.
- **The database layer** (migrations, models, `RoundSession`, seeds, the demo): run against a real Postgres 16, with 150 random rounds covering every way a battle can end, Time Warp, captures, and reloading each round from its saved moves. That check used ActiveRecord 6.1 with Devise stubbed out, because Rails 8.1 could not be installed where the code was written. It has since been run under Rails 8.1 on Ruby 3.3.6 (migrations, seeds, the demo, and the RSpec specs in `spec/models` and `spec/services`). **It has not been run under Ruby 4.0.5**, so the first run in the Codespace is the real test.
- **The web layer** (`spec/requests/game_flow_spec.rb`): 17 request specs cover sign-in redirects, starting a game against the computer or a person, the roster pick flow, a round page that shows only your own hand (no opponent hand, no seed), the face-down Gate Card, playing a move with the computer answering, illegal moves, outsiders being refused, and CSRF rejection. 52 RSpec examples pass in total. The pages were never looked at in a real browser, so check the layout yourself.

## What the engine does

| File | Job |
|---|---|
| `battle_setup.rb` | Builds a battle whose hands are dealt from a seed, so a round can be stored as just *(seed + move list)* and rebuilt exactly |
| `battle.rb` | The state machine for one battle: turns, the 2-action budget, several units per side (a Trap, second Bakugan or support piece), combining, per-unit threats and defeats, skip-skip, caps, tie and loss results |
| `support_piece.rb`, `add_on.rb` | A Battle Gear/Mobile Assault waiting to be brought in, and a Trap or second Bakugan waiting to be thrown in |
| `ledger.rb` | The append-only move log. Works out which moves are voided (nullify chains, Time Warp) and each unit's current G-Power |
| `effect_resolver.rb`, `formulas.rb` | Turns a card's effects into G-Power changes, once, when it is played (halving, clipping, "to base level") |
| `hand.rb`, `hand_builder.rb` | The fluid 2/2/2 hand: fallbacks, refills, fusions as extras, held-back conditional cards, guaranteed Gate-negating spell |
| `resolution.rb`, `unit_pairing.rb` | Life Gauge loss, capture at 500+, draw, and the "highest against highest" pairing for several units |
| `computer_player.rb` | Plays not to lose: tries each move on a copy of the battle and avoids the ones that lose immediately |
| `conditions.rb` | Condition rules, one named rule per card condition |
| `card.rb`, `effect.rb`, `unit.rb`, `gate_card.rb`, `move.rb` | The plain objects the engine works with |

The Rails models connect to it with `ability.to_engine_card`, `effect.to_engine_effect`, `round_unit.to_engine_unit(seat)`, and `gate_card.to_engine_gate`.

## How a round is saved

Set-up (the Gate Card being set, each Bakugan thrown in) is logged as moves numbered 0 and below, so battle moves still count from 1 and the replay is untouched. The log never shows which Gate Card was set until it is opened.


A round is stored as its **inputs**: the seed (game seed + round number) and the list of moves. To act, `RoundSession` rebuilds the engine battle by replaying the saved moves, applies the new move, then saves it and refreshes the cached columns (G-Power, counters, hands, which moves are voided, Life Gauges, captures). Nothing derived is ever the source of truth, so a bug in a cache can't corrupt a game: `RoundSession#sync!` rebuilds all of it.

Two things this depends on, both covered by tests: dealing hands from a seed is deterministic (the card pool is read in `id` order), and replaying a log gives an identical battle (60 seeded battles, including Time Warp, nullify chains, and refills).

Seats: inside a round, the player who set the Gate Card is engine seat `:p1` and the other is `:p2`.

## Rules I had to interpret

You didn't state these outright, so I made a choice. Each one is a small change in `battle.rb` if you disagree.

1. **What counts as a threat.** An attack-role move that leaves the attacker strictly *ahead*. The threatened player must answer it immediately, by getting level or ahead, or by nullifying the attack. A defense that only levels the score is a successful defense and the battle continues. If the defense that answered a threat is later nullified, the threat is back.
2. **How a bad answer loses.** A skip or a counter-attack while threatened loses at once, with the margin measured before the move. A defense that falls short loses with the margin measured after its effects.
3. **Skip-skip** means two consecutive skips by *different* players. One player skipping both of their actions does not end the battle.
4. **Caps exhausted** means neither player can legally play any card. If only one side is out of cards, the battle keeps going.
5. **Opening the Gate Card** can be done by either player, once. Under threat it counts as a defense if it lifts the player above the attacker.
6. **Nullify** aims at the attack threatening you by default (otherwise the opponent's latest active ability). The battle screen lets you pick any of the opponent's active abilities.
7. **Time Warp** voids abilities and Gate openings after the chosen move. Throws, combines, and skips are untouched. Point 0 rewinds everything. Counters never go back down.
8. **Halving** applies to numeric harm from cards with the attack role, rounded up to the nearest 10. For a transfer, both sides are halved.
9. **Counters.** A double ability adds 2 to the ability count. A hybrid with an attack role adds 1 to the attack count.

## Block, revive, detach and multiply (spelled out on each card)

These four effects can mean many things, so each card says exactly what it does in the effect's `params` (a JSON column on `effects`). The engine checks the details when a card is saved, and a card with missing or unknown details is rejected.

| Effect | Params | What it does |
| --- | --- | --- |
| `block` | `what`: any of `abilities`, `attacks`, `defenses`, `spells`, `gate`, `bring_in`, `throw`, `combine`. `lasts`: a number of the blocked player's actions (default 1) or `"round"`. `condition`: optional (`ahead`, `behind`, ...), judged from the blocked player's side. | The blocked player can't take those actions. Skipping is always allowed. Nullifying the card that laid the block lifts it. |
| `revive` | `what`: `"card"` or `"unit"`. For a card: optional `category`. For a unit: optional `amount` (otherwise base G-Power). | Puts your last used card back in hand (it still counts against the caps), or brings back your last defeated unit and cancels that loss. A nullified revive is undone. |
| `detach` | none | The opponent's support piece loses its G-Power and its cards for the round. A nullified detach puts the piece back. |
| `multiply` | `of`: `"own_last"`, `"opponent_last"` or `"power"`. `factor` (default 2). `reflect: true` (only with `opponent_last`). | Multiplies that ability's G-Power changes (or a unit's G-Power). With `reflect`, the opponent's last ability is undone and lands on its own unit instead, times the factor (Wall Burst). |

Stormwing in the seeds uses all four.

## Gate Cards with effects

A Gate Card has an attribute bonus and can also have effects of its own (`effects` with `gate_card_id`). **Only the player who set the Gate Card can open it.** The effects resolve when it is opened, like an ability's effects, and act for the setter ("self" is the setter, "opponent" is the setter's opponent). Nullifying the Gate Card or Time Warp takes every effect away with the bonus. A Gate Card can use add, subtract, transfer, set, halve_incoming, block, detach, multiply and revive; it can't nullify or time warp. The Gate Card is saved with the round (`rounds.gate_snapshot`), the computer can't see a closed Gate Card the human set, and the setter (only) sees its effect text while it is face down.

## Waiting for the other player

A waiting screen asks a tiny status URL (`/rounds/:id/status`, `/games/:id/status`) every 3 seconds and reloads only when something has changed, instead of rebuilding the whole page every few seconds.

## Capturing Bakugan is optional

When a game starts, the creator says whether capture is allowed, and the other player is asked on the game page. Rosters can't be picked until both have answered (the computer always says yes). Capture only happens if both said yes. With capture off, a big margin only costs Life Gauge, and the game ends only when a Life Gauge reaches 0.

## Numbers come in multiples of 50

Base G-Powers (Bakugan, Traps, support pieces), Gate Card bonuses and fixed effect amounts must be multiples of 50; the models reject anything else. Amounts worked out during play can still land on other multiples of 10 (halving rounds up to the next 10).

Mobile Assault pieces behave exactly like Battle Gear for now.

## Rules for several units (decided with you)

- A card's *owner* is the unit whose hand holds it. An attack is judged between the owner's power and the power of the unit it is aimed at (`target_unit`, default: the opponent's main unit). An effect with scope `all` hits every unit on that side.
- A defense or spell from either of your units can answer a threat to a unit. Its "self" effects land on the threatened unit unless you pass `for_unit`.
- A threatened unit that is not answered is defeated by its margin, leaves the round with its cards, and its owner's Life Gauge drops. The round goes on until a side has no unit left. With two threats, each answer deals with one, and anything unanswered when the turn ends is defeated.
- Throwing in a Trap or second Bakugan costs 1 action and can't answer a threat. Combining costs 1 action, pools the two units into one total, and defeats them together (the margin is charged once, and a margin of 500+ captures both).
- Skip-skip and exhausted caps match your units highest against highest; a unit with no partner is unopposed.
- A player brings one add-on: a support piece, a Trap, or a second Bakugan.

## Changes from the design we discussed

- The `attribute` column is called **`element`**, because Rails reserves the word `attribute`.
- `effects` has a **`side`** column ("self" or "opponent"), which I had left out. Without it an effect can't say who it acts on. It defaults per operation, so a halving effect acts on yourself.
- `active_effects` has **no `active` flag**. Whether an effect still counts is read from whether its move was voided.
- **Hands refill inside the battle.** They used to refill after the end-of-action check, which could end a battle early.

## The computer player

It plays not to lose. For each move it could make it tries the move on a copy of the battle (seeing only what a human in its seat could see), then assumes the opponent's worst visible reply (skip, open the Gate Card, bring in a piece, throw in, combine). Among moves that don't lose it prefers the ones that leave it further ahead in total G-Power, to the nearest 100 so its play still varies. It doesn't try to predict hidden cards.

## Not built yet

- **Polish for the battle screen** (it works but is plain), and more card data beyond the starter seeds.
