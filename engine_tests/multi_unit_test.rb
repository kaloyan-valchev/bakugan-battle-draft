require_relative "helper"

describe "several units per side" do
  def trap(seat, power, hand: [], kind: :trap)
    AddOn.new(unit: Unit.new(id: :"#{seat}_trap", name: "trap", seat: seat, element: :pyrus,
                             base_power: power, kind: kind),
              hand: hand)
  end

  # P1 has a Trap waiting (and P2 may too).
  def squad(p1: 800, p2: 700, p1_trap: 500, p2_trap: nil, p1_hand: [spare(1), spare(2)],
            p2_hand: [spare(98), spare(97)], p1_trap_hand: [spare(5)], p2_trap_hand: [spare(6)], **options)
    add_ons = {}
    add_ons[:p1] = trap(:p1, p1_trap, hand: p1_trap_hand) if p1_trap
    add_ons[:p2] = trap(:p2, p2_trap, hand: p2_trap_hand) if p2_trap
    battle(p1: p1, p2: p2, p1_hand: p1_hand, p2_hand: p2_hand, add_ons: add_ons, **options)
  end

  def attack(id, amount, **effect)
    card(id, [:attack], [fx(:subtract, amount: amount, **effect)])
  end

  def defense(id, amount)
    card(id, [:defense], [fx(:add, amount: amount)])
  end

  # P2 opens with a skip, P1 throws its Trap in and skips: P2 to move.
  def with_trap_in(b)
    b.skip(:p2)
    b.throw_in(:p1)
    b.skip(:p1)
    b
  end

  describe "throwing in" do
    it "puts the Trap on the field for 1 action, with its own cards, and changes no totals" do
      b = squad(p1_trap_hand: [spare(5)])
      _(b.units_in_fight(:p1).map(&:id)).must_equal [:p1]
      _(b.hand(:p1).map(&:id)).must_equal [1, 2]
      b.skip(:p2)
      b.throw_in(:p1)
      _(b.units_in_fight(:p1).map(&:id)).must_equal [:p1, :p1_trap]
      _(b.hand(:p1).map(&:id)).must_equal [1, 2, 5]
      _(b.power(:p1)).must_equal 800
      _(b.actions_left).must_equal 1
      _(b.abilities_used[:p1]).must_equal 0
    end

    it "can only be done once, and only when there is something to throw" do
      b = squad
      b.skip(:p2)
      b.throw_in(:p1)
      _ { b.throw_in(:p1) }.must_raise IllegalMove
      _ { squad(p1_trap: nil).throw_in(:p2) }.must_raise IllegalMove
    end

    it "keeps the Trap's cards out of reach until it is thrown in" do
      b = squad
      _(b.playable?(:p1, spare(5))).must_equal false
      _(b.playable_cards(:p1).map(&:id)).wont_include 5
    end

    it "keeps the battle going while a unit is still waiting to be thrown in" do
      b = squad(p1_hand: [], p2_hand: [], p1_trap_hand: [])
      b.skip(:p2)
      _(b.finished?).must_equal false
      b.throw_in(:p1)
      _(b.finished?).must_equal true
    end
  end

  describe "an attack aimed at one unit" do
    it "defeats only the Trap when it goes unanswered, and the round goes on" do
      b = with_trap_in(squad(p2_hand: [attack(10, 100), spare(98)]))
      b.play_ability(:p2, attack(10, 100), target_unit: :p1_trap)
      b.skip(:p2)
      b.skip(:p1)

      _(b.finished?).must_equal false
      _(b.outcomes.map { |o| [o.loser, o.margin, o.loser_unit] }).must_equal [[:p1, 300, [:p1_trap]]]
      _(b.units_in_fight(:p1).map(&:id)).must_equal [:p1]
    end

    it "takes the defeated unit's cards out of play" do
      b = with_trap_in(squad(p2_hand: [attack(10, 100), spare(98)], p1_trap_hand: [spare(5)]))
      b.play_ability(:p2, attack(10, 100), target_unit: :p1_trap)
      b.skip(:p2)
      b.skip(:p1)
      _(b.hand(:p1).map(&:id)).wont_include 5
      _ { b.play_ability(:p1, spare(5)) }.must_raise IllegalMove
    end

    it "is harmless when it leaves the attacking unit behind its target" do
      b = with_trap_in(squad(p2: 450, p2_hand: [attack(10, 10), spare(98)]))
      b.play_ability(:p2, attack(10, 10), target_unit: :p1_trap)    # trap 490 > 450
      _(b.threatened?(:p1)).must_equal false
    end

    it "aims at the opponent's main unit by default" do
      b = with_trap_in(squad(p2_hand: [attack(10, 100), spare(98)]))
      b.play_ability(:p2, attack(10, 100))
      _(b.power(:p1)).must_equal 700
    end
  end

  describe "answering for a unit" do
    def attacked_trap
      b = with_trap_in(squad(p1_hand: [defense(3, 400), spare(1)], p2_hand: [attack(10, 100), spare(98)]))
      b.play_ability(:p2, attack(10, 100), target_unit: :p1_trap)    # trap 400, P2 main 700
      b.skip(:p2)
      b
    end

    it "lets the main Bakugan's defense cover the threatened Trap by default" do
      b = attacked_trap
      b.play_ability(:p1, defense(3, 400))
      _(b.power_of(b.units_in_fight(:p1).last)).must_equal 800
      _(b.power(:p1)).must_equal 800
      _(b.threatened?(:p1)).must_equal false
      _(b.finished?).must_equal false
    end

    it "fails if the defense was pointed at the wrong unit" do
      b = attacked_trap
      b.play_ability(:p1, defense(3, 400), for_unit: :p1)
      _(b.outcomes.map(&:loser_unit)).must_equal [[:p1_trap]]
    end

    it "does not let a throw-in answer a threat: the threatened unit is defeated" do
      b = squad(p2_hand: [attack(10, 150), spare(98)])
      b.skip(:p2)
      b.play_ability(:p1, spare(1))
      b.skip(:p1)
      b.play_ability(:p2, attack(10, 150))    # P1 main 650 against 700
      b.skip(:p2)
      b.throw_in(:p1)
      _(b.outcomes.map { |o| [o.loser_unit, o.margin] }).must_equal [[[:p1], 50]]
      _(b.units_in_fight(:p1).map(&:id)).must_equal [:p1_trap]
      _(b.finished?).must_equal false
    end
  end

  describe "an attack on every unit" do
    def under_fire(p1_hand)
      b = squad(p2: 900, p1_hand: p1_hand + [spare(1)], p2_hand: [attack(11, 100, scope: :all), spare(98)])
      b.skip(:p2)
      b.throw_in(:p1)
      b.skip(:p1)
      b.play_ability(:p2, attack(11, 100, scope: :all))    # main 700, trap 400 against P2's 900
      b.skip(:p2)
      b
    end

    it "threatens both units" do
      b = under_fire([defense(3, 300), defense(4, 600)])
      _(b.threatened_units(:p1).map(&:id)).must_equal [:p1, :p1_trap]
    end

    it "is survived if both units are answered within the turn" do
      b = under_fire([defense(3, 300), defense(4, 600)])
      b.play_ability(:p1, defense(3, 300), for_unit: :p1)
      _(b.threatened_units(:p1).map(&:id)).must_equal [:p1_trap]
      b.play_ability(:p1, defense(4, 600))
      _(b.threatened?(:p1)).must_equal false
      _(b.outcomes).must_be_empty
    end

    it "costs the unit that was not answered when the turn runs out" do
      b = under_fire([defense(3, 300), defense(4, 600)])
      b.play_ability(:p1, defense(3, 300), for_unit: :p1)
      b.skip(:p1)
      _(b.outcomes.map { |o| [o.loser_unit, o.margin] }).must_equal [[[:p1_trap], 500]]
      _(b.current_seat).must_equal :p2
    end
  end

  describe "combining" do
    it "pools the power, and a pooled total can answer a threat" do
      b = with_trap_in(squad(p2_hand: [attack(10, 50), spare(98)]))
      b.play_ability(:p2, attack(10, 50), target_unit: :p1_trap)    # trap 450 against 700
      b.skip(:p2)
      b.combine(:p1)                                                 # 800 + 450 = 1250
      _(b.threatened?(:p1)).must_equal false
      _(b.combined_unit_ids(:p1)).must_equal [:p1, :p1_trap]
    end

    it "costs an action, and needs two units that are not combined yet" do
      b = squad
      b.skip(:p2)
      _ { b.combine(:p1) }.must_raise IllegalMove
      b.throw_in(:p1)
      b.combine(:p1)
      _(b.combined_unit_ids(:p1)).must_equal [:p1, :p1_trap]
      _(b.current_seat).must_equal :p2            # throw-in and combine were its two actions
      _ { b.combine(:p1) }.must_raise IllegalMove
    end

    it "defeats both units together, charging the margin once" do
      b = squad(p1: 600, p1_trap: 500, p2_hand: [attack(10, 50), attack(12, 800), spare(98)])
      with_trap_in(b)
      b.play_ability(:p2, attack(10, 50), target_unit: :p1_trap)
      b.skip(:p2)
      b.combine(:p1)
      b.skip(:p1)
      b.play_ability(:p2, attack(12, 800), target_unit: :p1_trap)   # takes the Trap to 0: pooled 600 vs 700
      b.skip(:p2)
      b.skip(:p1)

      _(b.finished?).must_equal true
      _(b.outcomes.map { |o| [o.loser, o.margin, o.loser_unit] }).must_equal [[:p1, 100, [:p1, :p1_trap]]]
      _(b.result.winner).must_equal :p2
    end
  end

  describe "ending on skip-skip or the caps" do
    def full_field(p1_power:, p1_trap:, p2_power:, p2_trap:)
      squad(p1: p1_power, p1_trap: p1_trap, p2: p2_power, p2_trap: p2_trap)
    end

    it "matches the highest unit against the highest, then the next against the next" do
      b = full_field(p1_power: 900, p1_trap: 500, p2_power: 800, p2_trap: 600)
      b.throw_in(:p2)
      b.throw_in(:p1)
      b.skip(:p1)
      b.skip(:p2)

      _(b.result.reason).must_equal :skip_skip
      _(b.outcomes.map { |o| [o.loser, o.margin] }.sort).must_equal [[:p1, 100], [:p2, 100]]
      _(b.result.outcome).must_equal :tie
    end

    it "leaves a unit with no partner unopposed" do
      b = full_field(p1_power: 900, p1_trap: 500, p2_power: 800, p2_trap: 600)
      b.throw_in(:p2)
      b.throw_in(:p1)
      b.combine(:p1)
      b.skip(:p2)
      b.skip(:p2)
      b.skip(:p1)

      _(b.outcomes.map { |o| [o.loser, o.margin, o.loser_unit] }).must_equal [[:p2, 600, [:p2]]]
      _(b.result.winner).must_equal :p1
    end
  end

  describe "everything else still applies per unit" do
    it "gives the Gate bonus to every unit that shares its attribute" do
      gate = GateCard.new(id: 1, name: "Reactor", element: :pyrus, bonus: 100)
      b = squad(gate: gate)
      b.skip(:p2)
      b.throw_in(:p1)
      b.open_gate(:p1)
      _(b.power(:p1)).must_equal 900
      _(b.power_of(b.units_in_fight(:p1).last)).must_equal 600
    end

    it "keeps a throw-in and a combine when Time Warp rewinds" do
      warp = card(5, [:spell], [fx(:time_warp)])
      b = squad(p2_hand: [warp, spare(98)])
      b.skip(:p2)
      b.throw_in(:p1)
      b.combine(:p1)
      b.play_ability(:p2, warp, warp_to: 0)
      _(b.units_in_fight(:p1).length).must_equal 2
      _(b.combined_unit_ids(:p1)).must_equal [:p1, :p1_trap]
    end

    it "halves incoming attacks only on the unit that has the halving" do
      b = with_trap_in(squad(p1_options: { incoming_attack_factor: 0.5 },
                             p2_hand: [attack(10, 100), attack(12, 100), spare(98)]))
      b.play_ability(:p2, attack(10, 100), target_unit: :p1_trap)
      _(b.power_of(b.units_in_fight(:p1).last)).must_equal 400
      b.play_ability(:p2, attack(12, 100), target_unit: :p1)
      _(b.power(:p1)).must_equal 750
    end

    it "rebuilds the same battle when replayed from its log" do
      make = lambda do
        squad(p1_hand: [defense(3, 400), spare(1)], p2_hand: [attack(10, 100), attack(12, 100), spare(98)])
      end
      b = with_trap_in(make.call)
      b.play_ability(:p2, attack(10, 100), target_unit: :p1_trap)
      b.play_ability(:p2, attack(12, 100), target_unit: :p1)
      b.play_ability(:p1, defense(3, 400))
      copy = make.call.replay(b.log_entries)

      _(copy.log_entries).must_equal b.log_entries
      _(copy.power(:p1)).must_equal b.power(:p1)
      _(copy.threatened?(:p1)).must_equal b.threatened?(:p1)
      _(copy.outcomes.map(&:to_a)).must_equal b.outcomes.map(&:to_a)
    end
  end
end
