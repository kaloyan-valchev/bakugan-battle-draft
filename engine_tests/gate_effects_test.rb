require_relative "helper"

describe "Gate Card effects" do
  def gate(*effects, setter: :p1, bonus: 0, element: nil)
    GateCard.new(id: 1, name: "Gate", element: element, bonus: bonus, effects: effects, setter: setter)
  end

  def nullify_gate
    card(5, [:spell], [fx(:nullify_gate)])
  end

  # P2 skips, then the setter opens the Gate Card. (P2 moves first in a round.)
  def opened(g, p1: 600, p2: 700, p1_hand: [spare(1)], p2_hand: [spare(98)], **options)
    b = battle(p1: p1, p2: p2, gate: g, p1_hand: p1_hand, p2_hand: p2_hand, **options)
    b.skip(:p2)
    b.open_gate(g.setter)
    b
  end

  it "can only be opened by the player who set it" do
    g = gate(fx(:add, amount: 100))                       # set by P1
    b = battle(gate: g, p1_hand: [spare(1)], p2_hand: [spare(98)])
    _(b.options(:p2).map { |o| o[:kind] }).wont_include :open_gate
    _ { b.open_gate(:p2) }.must_raise IllegalMove
    b.skip(:p2)
    _(b.options(:p1).map { |o| o[:kind] }).must_include :open_gate
  end

  it "acts for the setter" do
    b = opened(gate(fx(:add, amount: 100)))
    _(b.power(:p1)).must_equal 700
    _(b.power(:p2)).must_equal 700
  end

  it "acts for the setter when P2 is the setter too" do
    g = gate(fx(:add, amount: 100), setter: :p2)
    b = battle(gate: g, p1_hand: [spare(1)], p2_hand: [spare(98)])
    b.open_gate(:p2)
    _(b.power(:p2)).must_equal 800
    _(b.power(:p1)).must_equal 600
  end

  it "can hit the setter's opponent" do
    b = opened(gate(fx(:subtract, amount: 100)))
    _(b.power(:p2)).must_equal 600
    _(b.power(:p1)).must_equal 600
  end

  it "stacks with the attribute bonus" do
    b = opened(gate(fx(:add, amount: 100), bonus: 50, element: :pyrus))
    _(b.power(:p1)).must_equal 750
  end

  it "does nothing until opened" do
    b = battle(gate: gate(fx(:add, amount: 100)), p1_hand: [spare(1)], p2_hand: [spare(98)])
    _(b.power(:p1)).must_equal 600
  end

  it "is cancelled when the Gate Card is nullified" do
    g = gate(fx(:add, amount: 100), bonus: 50, element: :pyrus)
    b = opened(g, p2_hand: [nullify_gate, spare(98)])
    _(b.power(:p1)).must_equal 750
    b.skip(:p1)
    b.play_ability(:p2, nullify_gate)
    _(b.power(:p1)).must_equal 600
  end

  it "is rewound by Time Warp" do
    warp = card(6, [:spell], [fx(:time_warp)])
    b = opened(gate(fx(:add, amount: 100)), p2_hand: [warp, spare(98)])
    b.skip(:p1)
    b.play_ability(:p2, warp, warp_to: 0)
    _(b.power(:p1)).must_equal 600
    _(b.options(:p1).map { |o| o[:kind] }).must_include :open_gate   # closed again
  end

  it "can halve attacks aimed at the setter" do
    atk = card(2, [:attack], [fx(:subtract, amount: 200)])
    b = opened(gate(fx(:halve_incoming)), p1: 800, p2: 700, p2_hand: [atk, spare(98)])
    b.skip(:p1)
    b.play_ability(:p2, atk)
    _(b.power(:p1)).must_equal 700
  end

  it "can lay a block on the setter's opponent" do
    atk = card(2, [:attack], [fx(:subtract, amount: 100)])
    b = opened(gate(fx(:block, params: { what: "attacks", lasts: 2 })), p2_hand: [atk, spare(98)])
    b.skip(:p1)
    _(b.playable?(:p2, atk)).must_equal false
  end

  it "reaches every opposing unit with scope all" do
    trap = AddOn.new(unit: Unit.new(id: :p2_trap, name: "t", seat: :p2, element: :pyrus, base_power: 400, kind: :trap),
                     hand: [spare(6)])
    b = battle(gate: gate(fx(:subtract, amount: 100, scope: :all)), p1_hand: [spare(1)], p2_hand: [spare(98)],
               add_ons: { p2: trap })
    b.skip(:p2)
    b.play_ability(:p1, b.hand(:p1).first)
    b.skip(:p1)
    b.throw_in(:p2)
    b.skip(:p2)
    b.open_gate(:p1)
    _(b.power(:p2)).must_equal 600
    _(b.power_of(b.units_in_fight(:p2).last)).must_equal 300
  end

  it "counts as a way to answer a threat, since it changes the totals" do
    atk = card(2, [:attack], [fx(:subtract, amount: 150)])
    b = battle(p1: 600, p2: 700, gate: gate(fx(:add, amount: 200)), p1_hand: [spare(1)], p2_hand: [atk, spare(98)])
    b.play_ability(:p2, atk)                    # P1 at 450, behind 700
    b.open_gate(:p1)                            # +200: 650, still behind
    _(b.finished?).must_equal true
  end

  describe "the card itself" do
    it "refuses effects a Gate Card can't have" do
      _ { gate(fx(:nullify_ability)) }.must_raise ArgumentError
      _ { gate(fx(:time_warp)) }.must_raise ArgumentError
    end

    it "needs to know who set it when it has effects" do
      _ { GateCard.new(name: "G", effects: [fx(:add, amount: 50)]) }.must_raise ArgumentError
      GateCard.new(name: "G", bonus: 50) # plain bonus cards need no setter
    end

    it "survives being saved and loaded" do
      g = gate(fx(:block, params: { what: ["attacks"] }), fx(:add, amount: 50), bonus: 100, element: :aquos)
      copy = GateCard.from_h(Marshal.load(Marshal.dump(g.to_h)))
      _(copy.to_h).must_equal g.to_h
    end
  end

  describe "hidden from the other player" do
    it "swaps a closed Gate Card the other player set for a blank one in their view" do
      g = gate(fx(:add, amount: 500), bonus: 100, element: :pyrus)
      b = battle(gate: g, p1_hand: [spare(1)], p2_hand: [spare(98)])
      _(b.masked_for(:p2).ledger.gate.effects).must_be_empty
      _(b.masked_for(:p2).ledger.gate.bonus).must_equal 0
      _(b.masked_for(:p1).ledger.gate.effects.length).must_equal 1
    end

    it "shows an opened Gate Card as it is" do
      g = gate(fx(:add, amount: 500))
      b = opened(g)
      _(b.masked_for(:p2).ledger.gate.effects.length).must_equal 1
    end
  end

  it "plays out whole random battles and rebuilds the same battle from its log" do
    templates = [
      [fx(:add, amount: 100)], [fx(:subtract, amount: 100)], [fx(:add, amount: 50, scope: :all), fx(:subtract, amount: 50)],
      [fx(:halve_incoming)], [fx(:block, params: { what: "attacks" })]
    ]
    pool_templates = [
      [[:attack], [fx(:subtract, amount: 100)]], [[:defense], [fx(:add, amount: 150)]],
      [[:defense], [fx(:nullify_ability)]], [[:spell], [fx(:nullify_gate)]], [[:spell], [fx(:add, amount: 100)]]
    ]

    60.times do |seed|
      build = lambda do
        r = Random.new(seed)
        pools = BakuganEngine::SEATS.to_h do |seat|
          [seat, Array.new(12) { |i| c, e = pool_templates.sample(random: r); card((seat == :p1 ? 100 : 200) + i, c, e) }]
        end
        units = { p1: unit(:p1, r.rand(500..900)), p2: unit(:p2, r.rand(500..900)) }
        g = GateCard.new(id: 1, name: "G", element: :pyrus, bonus: 50, effects: templates.sample(random: r), setter: [:p1, :p2].sample(random: r))
        BattleSetup.build(units: units, pools: pools, seed: seed, gate: g)
      end

      b = build.call
      rng = Random.new(seed + 1)
      computers = { p1: ComputerPlayer.new(rng: rng), p2: ComputerPlayer.new(rng: rng) }
      steps = 0
      until b.finished?
        seat = b.current_seat
        b.perform(seat, computers[seat].choose(b, seat))
        steps += 1
        _(steps).must_be :<, 300
      end
      again = build.call.replay(b.log_entries)
      _(again.result.to_h).must_equal b.result.to_h
    end
  end
end
