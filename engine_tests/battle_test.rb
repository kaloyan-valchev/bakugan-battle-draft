require_relative "helper"

describe Battle do
  def attack(id, amount)
    card(id, [:attack], [fx(:subtract, amount: amount)])
  end

  def defense(id, amount)
    card(id, [:defense], [fx(:add, amount: amount)])
  end

  describe "the opening" do
    it "starts with P2 to move and one action left" do
      b = battle
      _(b.current_seat).must_equal :p2
      _(b.actions_left).must_equal 1
    end

    it "hands the turn to the other player after two actions" do
      b = battle(p1_hand: [spare(1), spare(3)], p2_hand: [spare(2)])
      b.skip(:p2)
      _(b.current_seat).must_equal :p1
      _(b.actions_left).must_equal 2

      b.play_ability(:p1, spare(1))
      _(b.current_seat).must_equal :p1
      _(b.actions_left).must_equal 1

      b.play_ability(:p1, spare(3))
      _(b.current_seat).must_equal :p2
      _(b.actions_left).must_equal 2
    end

    it "refuses a move from the wrong seat" do
      b = battle(p1_hand: [spare], p2_hand: [spare(2)])
      _ { b.skip(:p1) }.must_raise IllegalMove
    end
  end

  describe "attacks and the answer they demand" do
    it "treats an attack that leaves the attacker behind as harmless" do
      b = battle(p1: 900, p2: 600, p1_hand: [spare], p2_hand: [attack(1, 100)])
      b.play_ability(:p2, attack(1, 100))
      _(b.threatened?(:p1)).must_equal false
      b.skip(:p1)
      _(b.finished?).must_equal false
    end

    it "ends the battle when a threatening attack is skipped" do
      atk = attack(1, 50)
      b = battle(p1: 600, p2: 700, p1_hand: [spare], p2_hand: [atk])
      b.play_ability(:p2, atk)
      _(b.power(:p1)).must_equal 550
      _(b.threatened?(:p1)).must_equal true

      b.skip(:p1)
      _(b.result.winner).must_equal :p2
      _(b.result.margin).must_equal 150
      _(b.result.reason).must_equal :failed_response
    end

    it "does not treat equal power after an attack as a threat" do
      atk = attack(1, 50)
      b = battle(p1: 650, p2: 600, p1_hand: [spare], p2_hand: [atk])
      b.play_ability(:p2, atk)
      _(b.power(:p1)).must_equal b.power(:p2)
      _(b.threatened?(:p1)).must_equal false

      b.skip(:p1)
      _(b.finished?).must_equal false
    end

    it "counts a defense that only levels the score as a successful defense, and the battle goes on" do
      atk = attack(1, 100)
      level = card(2, [:defense], [fx(:add, amount: 150)])
      b = battle(p1: 600, p2: 650, p1_hand: [level, spare(3)], p2_hand: [atk, spare(4)])
      b.play_ability(:p2, atk)   # P1 is at 500 against 650
      _(b.threatened?(:p1)).must_equal true

      b.play_ability(:p1, level) # 500 + 150 = 650, exactly level
      _(b.power(:p1)).must_equal b.power(:p2)
      _(b.threatened?(:p1)).must_equal false
      _(b.finished?).must_equal false
    end

    it "brings the threat back when the defense that answered it is nullified" do
      atk = attack(1, 200)
      dfn = defense(2, 300)
      nul = card(3, [:defense], [fx(:nullify_ability)])
      b = battle(p1: 600, p2: 700, p1_hand: [dfn, spare(5)], p2_hand: [atk, nul, spare(9)])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, dfn)
      _(b.threatened?(:p1)).must_equal false
      b.play_ability(:p1, spare(5))

      defense_move = b.ledger.moves.find { |m| m.card&.id == 2 }
      b.play_ability(:p2, nul, target_move: defense_move.number)
      _(b.power(:p1)).must_equal 400
      _(b.threatened?(:p1)).must_equal true

      b.skip(:p2)
      b.skip(:p1)
      _(b.result.winner).must_equal :p2
      _(b.result.reason).must_equal :failed_response
    end

    it "aims a nullify at the attack that threatens you when no target is chosen" do
      nul = card(3, [:defense], [fx(:nullify_ability)])
      atk2 = attack(11, 200)
      b = battle(p1: 600, p2: 700, p1_hand: [nul, spare(5)], p2_hand: [atk2, spare(9)])
      b.play_ability(:p2, atk2)
      _(b.default_nullify_target(:p1).card.id).must_equal 11
      b.play_ability(:p1, nul)
      _(b.power(:p1)).must_equal 600
      _(b.threatened?(:p1)).must_equal false
    end

    it "accepts a defense that lifts the defender above the attacker, then allows a counter-attack" do
      atk = attack(1, 50)
      d = defense(2, 300)
      counter = attack(3, 100)
      b = battle(p1: 600, p2: 700, p1_hand: [d, counter, spare], p2_hand: [atk, spare(98)])
      b.play_ability(:p2, atk)

      b.play_ability(:p1, d)
      _(b.power(:p1)).must_equal 850
      _(b.threatened?(:p1)).must_equal false

      b.play_ability(:p1, counter)
      _(b.finished?).must_equal false
      _(b.threatened?(:p2)).must_equal true
      _(b.current_seat).must_equal :p2
    end

    it "loses when a defense falls short" do
      atk = attack(1, 50)
      weak = defense(2, 50)
      b = battle(p1: 600, p2: 700, p1_hand: [weak, spare], p2_hand: [atk])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, weak)
      _(b.result.winner).must_equal :p2
      _(b.result.margin).must_equal 100
    end

    it "accepts a nullifying defense even while still behind" do
      atk = attack(1, 100)
      nullifier = card(2, [:defense], [fx(:nullify_ability)])
      b = battle(p1: 600, p2: 700, p1_hand: [nullifier, spare], p2_hand: [atk, spare(98)])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, nullifier)

      _(b.finished?).must_equal false
      _(b.moves.first.voided_by).must_equal 2
      _(b.power(:p1)).must_equal 600
      _(b.threatened?(:p1)).must_equal false
    end

    it "lets a spell defend like a defense" do
      atk = attack(1, 50)
      spell = card(2, [:spell], [fx(:add, amount: 300)])
      b = battle(p1: 600, p2: 700, p1_hand: [spell, spare], p2_hand: [atk])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, spell)
      _(b.finished?).must_equal false
    end

    it "loses when a counter-attack is played while behind" do
      atk = attack(1, 50)
      counter = attack(2, 400)
      b = battle(p1: 600, p2: 700, p1_hand: [counter, spare], p2_hand: [atk])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, counter)
      _(b.result.winner).must_equal :p2
      _(b.result.margin).must_equal 150
    end

    it "counts opening the Gate Card as a defense when it lifts the defender above" do
      gate = GateCard.new(name: "Fire", element: :pyrus, bonus: 200)
      atk = attack(1, 50)
      b = battle(p1: 600, p2: 700, p2_element: :aquos, gate: gate,
                 p1_hand: [spare], p2_hand: [atk, spare(98)])
      b.play_ability(:p2, atk)
      b.open_gate(:p1)
      _(b.power(:p1)).must_equal 750
      _(b.finished?).must_equal false
    end
  end

  describe "hybrid cards" do
    it "passes the defense through nullify, then counts as an attack but is harmless from behind" do
      atk = attack(1, 100)
      reflector = card(2, [:defense, :attack], [fx(:nullify_ability), fx(:subtract, amount: 50)])
      b = battle(p1: 600, p2: 700, p1_hand: [reflector, spare], p2_hand: [atk, spare(98)])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, reflector)

      _(b.finished?).must_equal false
      _(b.power(:p1)).must_equal 600
      _(b.power(:p2)).must_equal 650
      _(b.threatened?(:p2)).must_equal false
      _(b.attacks_used[:p1]).must_equal 1
    end

    it "forces an answer when its counter-attack leaves the player ahead" do
      atk = attack(1, 50)
      reflector = card(2, [:defense, :attack], [fx(:nullify_ability), fx(:subtract, amount: 300)])
      b = battle(p1: 600, p2: 700, p1_hand: [reflector, spare], p2_hand: [atk, spare(98)])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, reflector)
      _(b.threatened?(:p2)).must_equal true
    end

    it "loses the whole card when its defense part fails" do
      atk = attack(1, 50)
      reflector = card(2, [:defense, :attack], [fx(:add, amount: 20)])
      b = battle(p1: 600, p2: 700, p1_hand: [reflector, spare], p2_hand: [atk])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, reflector)
      _(b.result.winner).must_equal :p2
      _(b.result.margin).must_equal 130
    end
  end

  describe "skipping" do
    it "ends the battle when both players skip, and compares G-Power" do
      b = battle(p1: 700, p2: 500, p1_hand: [spare], p2_hand: [spare(2)])
      b.skip(:p2)
      b.skip(:p1)
      _(b.result.reason).must_equal :skip_skip
      _(b.result.winner).must_equal :p1
      _(b.result.margin).must_equal 200
    end

    it "calls equal power a tie" do
      b = battle(p1: 600, p2: 600, p1_hand: [spare], p2_hand: [spare(2)])
      b.skip(:p2)
      b.skip(:p1)
      _(b.result.outcome).must_equal :tie
      _(b.result.winner).must_be_nil
    end

    it "doesn't end the battle when one player skips twice in a row" do
      b = battle(p1_hand: [spare(1)], p2_hand: [spare(2), spare(3)])
      b.play_ability(:p2, spare(2))
      b.skip(:p1)
      b.skip(:p1)
      _(b.finished?).must_equal false

      b.skip(:p2)
      _(b.result.reason).must_equal :skip_skip
    end
  end

  describe "caps" do
    it "allows at most 3 attacks per player" do
      attacks = (1..4).map { |i| attack(i, 10) }
      b = battle(p1: 500, p2: 900, p1_hand: attacks, p2_hand: [spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, attacks[0])
      b.play_ability(:p1, attacks[1])
      b.skip(:p2)
      b.skip(:p2)
      b.play_ability(:p1, attacks[2])

      _(b.attacks_used[:p1]).must_equal 3
      _(b.playable?(:p1, attacks[3])).must_equal false
    end

    it "allows at most 6 abilities, and a double ability counts as 2" do
      doubles = (1..4).map { |i| card(i, [:spell], [], counts_as: 2) }
      b = battle(p1: 500, p2: 900, p1_hand: doubles, p2_hand: [spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, doubles[0])
      b.play_ability(:p1, doubles[1])
      b.skip(:p2)
      b.skip(:p2)
      b.play_ability(:p1, doubles[2])

      _(b.abilities_used[:p1]).must_equal 6
      _(b.playable?(:p1, doubles[3])).must_equal false
    end

    it "ends the battle by comparing G-Power once nobody can play a card" do
      b = battle(p1: 700, p2: 500, p1_hand: [spare], p2_hand: [])
      b.skip(:p2)
      _(b.finished?).must_equal false
      b.play_ability(:p1, spare)
      _(b.result.reason).must_equal :caps_exhausted
      _(b.result.winner).must_equal :p1
    end
  end

  describe "the Gate Card" do
    let(:gate) { GateCard.new(name: "Fire", element: :pyrus, bonus: 100) }

    it "can be nullified by a spell once opened, and then can't be reopened" do
      negate = card(1, [:spell], [fx(:nullify_gate)])
      b = battle(p1: 600, p2: 700, gate: gate, p1_hand: [negate, spare], p2_hand: [spare(98)])

      _(b.playable?(:p1, negate)).must_equal false
      b.open_gate(:p2)
      _(b.power(:p1)).must_equal 700
      _(b.power(:p2)).must_equal 800

      b.play_ability(:p1, negate)
      _(b.power(:p1)).must_equal 600
      _(b.power(:p2)).must_equal 700
      _(b.ledger.gate_state).must_equal :nullified
      _ { b.open_gate(:p1) }.must_raise IllegalMove
    end
  end

  describe "effect amounts" do
    it "halves attack amounts against a unit with Battle Crusher, rounding up to 10" do
      transfer = card(1, [:attack], [fx(:transfer, amount: 400)])
      b = battle(p1: 600, p2: 700, p1_options: { incoming_attack_factor: 0.5 },
                 p1_hand: [spare], p2_hand: [transfer])
      b.play_ability(:p2, transfer)
      _(b.power(:p1)).must_equal 400
      _(b.power(:p2)).must_equal 900
    end

    it "rounds a halved amount up to the nearest 10" do
      subtract = attack(1, 450)
      b = battle(p1: 600, p2: 700, p1_options: { incoming_attack_factor: 0.5 },
                 p1_hand: [spare], p2_hand: [subtract])
      b.play_ability(:p2, subtract)
      _(b.power(:p1)).must_equal 370
    end

    it "only halves attacks, not spells" do
      spell = card(1, [:spell], [fx(:subtract, amount: 400)])
      b = battle(p1: 600, p2: 700, p1_options: { incoming_attack_factor: 0.5 },
                 p1_hand: [spare], p2_hand: [spell])
      b.play_ability(:p2, spell)
      _(b.power(:p1)).must_equal 200
    end

    it "never transfers more than the source has" do
      transfer = card(1, [:attack], [fx(:transfer, amount: 400)])
      b = battle(p1: 100, p2: 700, p1_hand: [spare], p2_hand: [transfer])
      b.play_ability(:p2, transfer)
      _(b.power(:p1)).must_equal 0
      _(b.power(:p2)).must_equal 800
    end

    it "works out 'transfer until base level' when the card is played" do
      boost = card(1, [:spell], [fx(:add, side: :self, amount: 300)])
      proudia = card(2, [:attack], [fx(:transfer, formula: :to_base_level)])
      b = battle(p1: 500, p2: 700, p1_hand: [boost, spare(97)], p2_hand: [proudia, spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, boost)
      b.skip(:p1)
      b.play_ability(:p2, proudia)

      _(b.power(:p1)).must_equal 500
      _(b.power(:p2)).must_equal 1000
    end
  end

  describe "Time Warp" do
    it "undoes effects but leaves the ability counters alone" do
      atk = attack(1, 100)
      d = defense(2, 300)
      warp = card(3, [:spell], [fx(:time_warp)])
      b = battle(p1: 600, p2: 700, p1_hand: [d, warp], p2_hand: [atk, spare(98)])
      b.play_ability(:p2, atk)
      b.play_ability(:p1, d)
      b.play_ability(:p1, warp, warp_to: 0)

      _(b.power(:p1)).must_equal 600
      _(b.power(:p2)).must_equal 700
      _(b.moves[0].voided_by).must_equal 3
      _(b.moves[1].voided_by).must_equal 3
      _(b.abilities_used[:p1]).must_equal 2
      _(b.abilities_used[:p2]).must_equal 1
    end

    it "needs a point earlier in the log" do
      warp = card(3, [:spell], [fx(:time_warp)])
      b = battle(p1_hand: [warp], p2_hand: [spare(98)])
      b.skip(:p2)
      _ { b.play_ability(:p1, warp) }.must_raise IllegalMove
      _ { b.play_ability(:p1, warp, warp_to: 99) }.must_raise IllegalMove
    end
  end

  describe "fusion abilities" do
    it "can't be played until their base ability has been played" do
      base = card(10, [:spell])
      fusion = card(11, [:spell], fusion_of: 10)
      b = battle(p1_hand: [base, fusion], p2_hand: [spare(98)])
      b.skip(:p2)
      _(b.playable?(:p1, fusion)).must_equal false
      b.play_ability(:p1, base)
      _(b.playable?(:p1, fusion)).must_equal true
    end
  end

  describe "card conditions" do
    it "only lets a conditional card be played when its condition holds" do
      cond = card(1, [:spell], condition_key: :opponent_over_400)
      b = battle(p1: 600, p2: 300, p1_hand: [cond, spare], p2_hand: [spare(98)])
      _(b.playable?(:p1, cond)).must_equal false

      b2 = battle(p1: 600, p2: 700, p1_hand: [cond, spare], p2_hand: [spare(98)])
      _(b2.playable?(:p1, cond)).must_equal true
    end
  end
end

describe "Gate Card availability and rule edge cases" do
  let(:gate) { GateCard.new(id: 7, name: "Reactor", element: :pyrus, bonus: 50) }

  it "does not end the battle on exhausted caps while the Gate Card is still closed" do
    b = battle(gate: gate, p1_hand: [], p2_hand: [])
    b.skip(:p2)
    _(b.finished?).must_equal false
    b.open_gate(:p1)
    _(b.finished?).must_equal true
    _(b.result.reason).must_equal :caps_exhausted
  end

  it "keeps a Gate-unlocked card unplayable until its Gate Card is open, for either player" do
    level2 = card(1, [:spell], [fx(:add, amount: 100)], unlock_gate_ids: [7])
    b = battle(gate: gate, p1_hand: [spare(2)], p2_hand: [level2])
    _(b.playable?(:p2, level2)).must_equal false
    b.skip(:p2)
    b.open_gate(:p1)
    _(b.playable?(:p2, level2)).must_equal true
  end

  it "makes a Gate-unlocked card unplayable again once the Gate Card is nullified" do
    level2 = card(1, [:spell], [fx(:add, amount: 100)], unlock_gate_ids: [7])
    negate = card(3, [:spell], [fx(:nullify_gate)])
    b = battle(gate: gate, p1_hand: [spare(2)], p2_hand: [level2, negate])
    b.skip(:p2)
    b.open_gate(:p1)
    b.play_ability(:p1, spare(2)) if b.playable?(:p1, spare(2))
    b.play_ability(:p2, negate) if b.current_seat == :p2
    _(b.playable?(:p2, level2)).must_equal false
  end

  it "rejects a card whose condition the engine does not know" do
    _ { card(1, [:attack], [], condition_key: :moon_phase) }.must_raise ArgumentError
  end
end
