require_relative "helper"

# Block, revive, detach and multiply are open-ended, so each card spells out what it does in `params`.
describe "special effects" do
  def attack(id, amount = 100)
    card(id, [:attack], [fx(:subtract, amount: amount)])
  end

  def blocker(id, what, **params)
    card(id, [:spell], [fx(:block, params: { what: what }.merge(params))])
  end

  def nullifier(id)
    card(id, [:defense], [fx(:nullify_ability)])
  end

  def trap(seat, power, hand: [])
    AddOn.new(unit: Unit.new(id: :"#{seat}_trap", name: "trap", seat: seat, element: :pyrus,
                             base_power: power, kind: :trap), hand: hand)
  end

  describe "validating cards" do
    it "rejects block, revive, detach and multiply cards that don't say what they mean" do
      _ { fx(:block) }.must_raise ArgumentError
      _ { fx(:block, params: { what: "everything" }) }.must_raise ArgumentError
      _ { fx(:block, params: { what: "attacks", lasts: 0 }) }.must_raise ArgumentError
      _ { fx(:block, params: { what: "attacks", condition: "nope" }) }.must_raise ArgumentError
      _ { fx(:revive) }.must_raise ArgumentError
      _ { fx(:revive, params: { what: "card", category: "dance" }) }.must_raise ArgumentError
      _ { fx(:detach, params: { which: "bakugan" }) }.must_raise ArgumentError
      _ { fx(:multiply) }.must_raise ArgumentError
      _ { fx(:multiply, params: { of: "own_last", reflect: true }) }.must_raise ArgumentError
    end

    it "keeps params when a card is saved and loaded" do
      original = card(1, [:spell], [fx(:block, params: { what: ["attacks", "gate"], lasts: "round", condition: "behind" })])
      copy = Card.from_h(Marshal.load(Marshal.dump(original.to_h)))
      _(copy.effects.first.params).must_equal original.effects.first.params
      _(copy.effects.first.side).must_equal :opponent
    end
  end

  describe "block" do
    it "stops the named kind of card for the blocked player's next action only" do
      atk = attack(1)
      b = battle(p1_hand: [atk, spare(2)], p2_hand: [blocker(10, "attacks"), spare(98)])
      b.play_ability(:p2, blocker(10, "attacks"))
      _(b.playable?(:p1, atk)).must_equal false
      _(b.playable?(:p1, spare(2))).must_equal true
      _ { b.play_ability(:p1, atk) }.must_raise IllegalMove
      _(b.options(:p1).none? { |o| o[:card]&.id == 1 }).must_equal true
      b.skip(:p1)
      _(b.playable?(:p1, atk)).must_equal true
    end

    it "can last several actions, or the whole round" do
      atk = attack(1)
      b = battle(p1_hand: [atk, spare(2)], p2_hand: [blocker(10, "attacks", lasts: 2), spare(98)])
      b.play_ability(:p2, b.hand(:p2).first)
      b.skip(:p1)
      _(b.playable?(:p1, atk)).must_equal false
      b.skip(:p1)
      _(b.playable?(:p1, atk)).must_equal true

      b = battle(p1_hand: [atk, spare(2)], p2_hand: [blocker(10, "attacks", lasts: "round"), spare(98)])
      b.play_ability(:p2, b.hand(:p2).first)
      b.skip(:p1)
      b.skip(:p1)
      b.skip(:p2)
      _(b.playable?(:p1, atk)).must_equal false
    end

    it "can stop every ability" do
      b = battle(p1_hand: [attack(1), spare(2)], p2_hand: [blocker(10, "abilities"), spare(98)])
      b.play_ability(:p2, b.hand(:p2).first)
      _(b.playable_cards(:p1)).must_be_empty
      _(b.options(:p1).map { |o| o[:kind] }).must_equal [:skip]
    end

    it "only bites while its condition holds, from the blocked player's point of view" do
      card10 = blocker(10, "attacks", condition: "behind")
      atk = attack(1)
      b = battle(p1: 600, p2: 700, p1_hand: [atk, spare(2)], p2_hand: [card10, spare(98)])
      b.play_ability(:p2, card10)
      _(b.playable?(:p1, atk)).must_equal false     # P1 is behind, so the block holds

      b = battle(p1: 800, p2: 700, p1_hand: [atk, spare(2)], p2_hand: [card10, spare(98)])
      b.play_ability(:p2, card10)
      _(b.playable?(:p1, atk)).must_equal true      # P1 is ahead: nothing to block
    end

    it "is lifted when the block itself is nullified" do
      atk = attack(1)
      cancel = nullifier(5)
      b = battle(p1_hand: [atk, cancel], p2_hand: [blocker(10, "attacks", lasts: "round"), spare(98)])
      b.play_ability(:p2, b.hand(:p2).first)
      _(b.playable?(:p1, atk)).must_equal false
      b.play_ability(:p1, cancel)
      _(b.playable?(:p1, atk)).must_equal true
    end

    it "can stop the Gate Card from being opened, a piece being brought in and a Trap being thrown in" do
      gate = GateCard.new(id: 1, name: "Gate", element: :pyrus, bonus: 50)
      gear = SupportPiece.new(id: 1, name: "Gear", power: 100)
      card10 = blocker(10, %w[gate bring_in throw])
      b = battle(p1_hand: [spare(1)], p2_hand: [card10, spare(98)], gate: gate,
                 supports: { p1: gear }, add_ons: { p1: trap(:p1, 400, hand: [spare(5)]) })
      kinds = ->(seat) { b.options(seat).map { |o| o[:kind] } }
      _(kinds.call(:p1)).must_include :bring_in
      b.play_ability(:p2, card10)
      _(kinds.call(:p1) - [:ability]).must_equal [:skip]
      _ { b.open_gate(:p1) }.must_raise IllegalMove
      _ { b.bring_in(:p1) }.must_raise IllegalMove
      _ { b.throw_in(:p1) }.must_raise IllegalMove
      b.skip(:p1)
      _(kinds.call(:p1)).must_include :bring_in
    end

    it "doesn't end the round early just because everything is blocked for now" do
      b = battle(p1_hand: [attack(1)], p2_hand: [blocker(10, "abilities")])
      b.play_ability(:p2, b.hand(:p2).first)
      _(b.finished?).must_equal false
      _(b.active_blocks(:p1).first[:actions_left]).must_equal 1
    end
  end

  describe "detach" do
    def gear_with(card_list)
      SupportPiece.new(id: 1, name: "Gear", power: 200, cards: card_list)
    end

    it "takes the piece's power and cards away for the rest of the round" do
      extra = card(7, [:spell], [fx(:add, amount: 40)])
      cut = card(10, [:spell], [fx(:detach)])
      b = battle(p1_hand: [spare(1)], p2_hand: [cut, spare(98)], supports: { p1: gear_with([extra]) })
      _(b.playable?(:p2, cut)).must_equal false          # nothing to detach yet
      b.skip(:p2)
      b.bring_in(:p1)
      _(b.power(:p1)).must_equal 800
      _(b.playable?(:p1, extra)).must_equal true
      b.skip(:p1)
      b.play_ability(:p2, cut)
      _(b.power(:p1)).must_equal 600
      _(b.playable?(:p1, extra)).must_equal false
    end

    it "puts the piece back if the detaching card is nullified" do
      extra = card(7, [:spell])
      cut = card(10, [:spell], [fx(:detach)])
      b = battle(p1_hand: [spare(1), nullifier(5)], p2_hand: [cut, spare(98)], supports: { p1: gear_with([extra]) })
      b.skip(:p2)
      b.bring_in(:p1)
      b.skip(:p1)
      b.play_ability(:p2, cut)
      _(b.power(:p1)).must_equal 600
      b.skip(:p2)
      b.play_ability(:p1, nullifier(5))
      _(b.power(:p1)).must_equal 800
      _(b.playable?(:p1, extra)).must_equal true
    end
  end

  describe "revive a card" do
    def heal
      card(1, [:spell], [fx(:add, amount: 50)])
    end

    def again(**params)
      card(2, [:spell], [fx(:revive, params: { what: "card" }.merge(params))])
    end

    it "needs a used card, then puts the last one back in hand to be played again" do
      b = battle(p1_hand: [heal, again, spare(3)], p2_hand: [spare(98)])
      b.skip(:p2)
      _(b.playable?(:p1, again)).must_equal false
      b.play_ability(:p1, heal)
      _(b.hand(:p1).map(&:id)).wont_include 1
      b.play_ability(:p1, again)
      _(b.hand(:p1).map(&:id)).must_include 1
      b.skip(:p2)
      b.skip(:p2)
      b.play_ability(:p1, heal)
      _(b.power(:p1)).must_equal 700
      _(b.abilities_used[:p1]).must_equal 3         # a revived card still uses up the caps
    end

    it "can be limited to one category" do
      b = battle(p1_hand: [heal, again(category: "attack"), spare(3)], p2_hand: [spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, heal)
      _(b.playable?(:p1, b.hand(:p1).find { |c| c.id == 2 })).must_equal false
    end

    it "loses the card again if the revive is nullified" do
      b = battle(p1_hand: [heal, again, spare(3)], p2_hand: [nullifier(5), spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, heal)
      b.play_ability(:p1, again)
      b.play_ability(:p2, nullifier(5))
      _(b.hand(:p1).map(&:id)).wont_include 1
    end
  end

  describe "revive a unit" do
    # P2 defeats P1's Trap, which leaves P1 with its second action of the turn.
    def after_defeat(revive_amount: nil)
      bring_back = card(9, [:spell], [fx(:revive, amount: revive_amount, params: { what: "unit" })])
      b = battle(p1: 800, p2: 700, p1_hand: [bring_back, spare(1)], p2_hand: [attack(2, 400), nullifier(5), spare(98)],
                 add_ons: { p1: trap(:p1, 500, hand: [spare(6)]) })
      b.skip(:p2)
      b.throw_in(:p1)
      b.skip(:p1)
      b.play_ability(:p2, b.hand(:p2).find { |c| c.id == 2 }, target_unit: :p1_trap)   # trap 500 -> 100
      b.skip(:p2)
      b.skip(:p1)                                                                       # no answer: the Trap falls
      b
    end

    def revive(b)
      b.play_ability(:p1, b.hand(:p1).find { |c| c.id == 9 })
    end

    it "brings a defeated unit back at its base level and takes the loss away" do
      b = after_defeat
      _(b.defeated_unit_ids).must_equal [:p1_trap]
      _(b.outcomes.length).must_equal 1
      _(b.playable?(:p1, b.hand(:p1).find { |c| c.id == 9 })).must_equal true
      revive(b)
      _(b.defeated_unit_ids).must_be_empty
      _(b.power_of(b.units_in_fight(:p1).last)).must_equal 500
      _(b.outcomes).must_be_empty
    end

    it "can't be played when no unit has fallen" do
      bring_back = card(9, [:spell], [fx(:revive, params: { what: "unit" })])
      b = battle(p1_hand: [bring_back], p2_hand: [spare(98)])
      b.skip(:p2)
      _(b.playable?(:p1, bring_back)).must_equal false
    end

    it "can bring it back at a set G-Power instead" do
      b = after_defeat(revive_amount: 300)
      revive(b)
      _(b.power_of(b.units_in_fight(:p1).last)).must_equal 300
    end

    it "sends the unit away again, and brings the loss back, if the revive is nullified" do
      b = after_defeat
      revive(b)
      b.play_ability(:p2, b.hand(:p2).find { |c| c.id == 5 })
      _(b.defeated_unit_ids).must_equal [:p1_trap]
      _(b.outcomes.length).must_equal 1
    end
  end

  describe "multiply" do
    it "doubles the player's own last ability" do
      boost = card(1, [:spell], [fx(:add, amount: 100)])
      twice = card(2, [:spell], [fx(:multiply, params: { of: "own_last" })])
      b = battle(p1_hand: [boost, twice], p2_hand: [spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, boost)
      _(b.playable?(:p1, twice)).must_equal true
      b.play_ability(:p1, twice)
      _(b.power(:p1)).must_equal 800
    end

    it "needs an earlier ability to work on" do
      twice = card(2, [:spell], [fx(:multiply, params: { of: "own_last" })])
      b = battle(p1_hand: [twice], p2_hand: [spare(98)])
      b.skip(:p2)
      _(b.playable?(:p1, twice)).must_equal false
    end

    it "can shrink the opponent's last ability" do
      weaken = card(2, [:defense], [fx(:multiply, params: { of: "opponent_last", factor: 0.5 })])
      b = battle(p1: 600, p2: 700, p1_hand: [weaken], p2_hand: [attack(3, 100), spare(98)])
      b.play_ability(:p2, attack(3, 100))              # P1 at 500, behind: must answer
      b.play_ability(:p1, weaken)                      # the hit is halved: 550 again
      _(b.power(:p1)).must_equal 550
    end

    it "reflects the opponent's ability back at the attacker, doubled" do
      wall = card(2, [:defense], [fx(:multiply, params: { of: "opponent_last", factor: 2, reflect: true })])
      b = battle(p1: 600, p2: 700, p1_hand: [wall], p2_hand: [attack(3, 100), spare(98)])
      b.play_ability(:p2, attack(3, 100))
      b.play_ability(:p1, wall)
      _(b.power(:p1)).must_equal 600
      _(b.power(:p2)).must_equal 500
      _(b.finished?).must_equal false
    end

    it "can double a unit's whole power" do
      double = card(2, [:spell], [fx(:multiply, params: { of: "power", factor: 2 })])
      b = battle(p1: 600, p1_hand: [double], p2_hand: [spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, double)
      _(b.power(:p1)).must_equal 1200
    end

    it "can halve the opponent's power" do
      halve = card(2, [:spell], [fx(:multiply, side: :opponent, params: { of: "power", factor: 0.5 })])
      b = battle(p2: 700, p1_hand: [halve], p2_hand: [spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, halve)
      _(b.power(:p2)).must_equal 350
    end
  end

  describe "in whole battles" do
    TEMPLATES = [
      [[:attack],  [[:subtract, { amount: 100 }]]],
      [[:attack],  [[:transfer, { amount: 150 }]]],
      [[:defense], [[:add, { amount: 200 }]]],
      [[:defense], [[:nullify_ability, {}]]],
      [[:spell],   [[:add, { amount: 100 }]]],
      [[:spell],   [[:block, { params: { what: "attacks", lasts: 2 } }]]],
      [[:spell],   [[:block, { params: { what: "abilities", lasts: "round", condition: "behind" } }]]],
      [[:spell],   [[:block, { params: { what: %w[gate throw bring_in] } }]]],
      [[:spell],   [[:revive, { params: { what: "card" } }]]],
      [[:spell],   [[:revive, { params: { what: "unit" } }]]],
      [[:spell],   [[:detach, {}]]],
      [[:spell],   [[:multiply, { params: { of: "own_last" } }]]],
      [[:defense], [[:multiply, { params: { of: "opponent_last", reflect: true } }]]],
      [[:spell],   [[:multiply, { side: :opponent, params: { of: "power", factor: 0.5 } }]]]
    ].freeze

    def pool(rng, first_id)
      Array.new(12) do |i|
        categories, effects = TEMPLATES.sample(random: rng)
        card(first_id + i, categories, effects.map { |op, opts| fx(op, **opts) })
      end
    end

    it "ends every battle within the caps and rebuilds the same battle from its log" do
      80.times do |seed|
        rng = Random.new(seed)
        mk = lambda do
          r = Random.new(seed)
          pools = { p1: pool(r, 100), p2: pool(r, 200) }
          units = { p1: unit(:p1, r.rand(500..900)), p2: unit(:p2, r.rand(500..900)) }
          gear = SupportPiece.new(id: 1, name: "Gear", power: 100, cards: [card(900, [:spell], [fx(:add, amount: 30)])])
          add_ons = { p2: AddOn.new(unit: Unit.new(id: :p2_trap, name: "t", seat: :p2, element: :pyrus, base_power: 400, kind: :trap),
                                    hand: pool(r, 300).first(3)) }
          gate = GateCard.new(id: 1, name: "Gate", element: :pyrus, bonus: 80)
          BattleSetup.build(units: units, pools: pools, seed: seed, gate: gate, supports: { p1: gear },
                            add_ons: { p2: { unit: add_ons[:p2].unit, pool: add_ons[:p2].hand } })
        end

        b = mk.call
        computers = { p1: ComputerPlayer.new(rng: rng), p2: ComputerPlayer.new(rng: rng) }
        steps = 0
        until b.finished?
          seat = b.current_seat
          b.perform(seat, computers[seat].choose(b, seat))
          steps += 1
          _(steps).must_be :<, 400
        end

        _(b.attacks_used.values.max).must_be :<=, MAX_ATTACKS
        _(b.abilities_used.values.max).must_be :<=, MAX_ABILITIES
        again = mk.call.replay(b.log_entries)
        _(again.result.to_h).must_equal b.result.to_h
        _(again.outcomes.map(&:to_h)).must_equal b.outcomes.map(&:to_h)
      end
    end
  end
end

describe "transfers" do
  it "mark their two halves as linked" do
    steal = card(1, [:attack], [fx(:transfer, amount: 100)])
    b = battle(p1_hand: [steal], p2_hand: [spare(98)])
    b.skip(:p2)
    b.play_ability(:p1, steal)
    halves = b.moves.last.contributions
    _(halves.length).must_equal 2
    _(halves.map(&:link).uniq.length).must_equal 1
    _(halves.map(&:link).first).wont_be_nil
    _(halves.sum(&:amount)).must_equal 0
  end

  it "leave other contributions unlinked" do
    boost = card(1, [:spell], [fx(:add, amount: 100)])
    b = battle(p1_hand: [boost], p2_hand: [spare(98)])
    b.skip(:p2)
    b.play_ability(:p1, boost)
    _(b.moves.last.contributions.map(&:link)).must_equal [nil]
  end
end
