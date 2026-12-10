require_relative "helper"

describe "hands during a battle" do
  it "refills a played card before checking whether anyone can still play" do
    hand = Hand.new(entries: [Hand::Entry.new(spare(1), :spell)], reserve: [spare(2)])
    b = Battle.new(units: { p1: unit(:p1, 700), p2: unit(:p2, 500) },
                   hands: { p1: hand, p2: [] })
    b.skip(:p2)
    b.play_ability(:p1, spare(1))

    _(b.finished?).must_equal false          # the reserve card came in, so the battle goes on
    _(b.hand(:p1).map(&:id)).must_equal [2]
  end

  it "describes a seat's cards as plain data for saving" do
    hand = Hand.new(entries: [Hand::Entry.new(spare(1), :spell)], reserve: [spare(2)])
    b = Battle.new(units: { p1: unit(:p1, 700), p2: unit(:p2, 500) },
                   hands: { p1: hand, p2: [] })
    b.skip(:p2)
    b.play_ability(:p1, spare(1))
    _(b.hand_state(:p1)).must_equal({ in_hand: [[2, :spell]], reserve: [], played: [1] })
  end

  it "ends by caps once the reserve is empty too" do
    hand = Hand.new(entries: [Hand::Entry.new(spare(1), :spell)], reserve: [spare(2)])
    b = Battle.new(units: { p1: unit(:p1, 700), p2: unit(:p2, 500) },
                   hands: { p1: hand, p2: [] })
    b.skip(:p2)
    b.play_ability(:p1, spare(1))
    b.play_ability(:p1, spare(2))
    _(b.result.reason).must_equal :caps_exhausted
  end

  it "brings a fusion into the hand when its base card is refilled in" do
    base = card(2, [:spell])
    fusion = card(3, [:spell], fusion_of: 2)
    hand = Hand.new(entries: [Hand::Entry.new(spare(1), :spell)], reserve: [base],
                    fusions: { 2 => [fusion] })
    b = Battle.new(units: { p1: unit(:p1, 700), p2: unit(:p2, 500) },
                   hands: { p1: hand, p2: [spare(9)] })
    b.skip(:p2)
    b.play_ability(:p1, spare(1))
    _(b.hand(:p1).map(&:id).sort).must_equal [2, 3]
  end
end

describe "rebuilding a battle from its seed and moves" do
  TEMPLATES = [
    [[:attack],  [[:subtract, { amount: 100 }]]],
    [[:attack],  [[:transfer, { amount: 150 }]]],
    [[:defense], [[:add, { amount: 200 }]]],
    [[:defense], [[:nullify_ability, {}]]],
    [[:spell],   [[:add, { amount: 100 }]]],
    [[:spell],   [[:nullify_gate, {}]]],
    [[:spell],   [[:time_warp, {}]]],
    [[:defense, :attack], [[:nullify_ability, {}], [:subtract, { amount: 80 }]]]
  ].freeze

  def random_pool(rng, first_id)
    Array.new(14) do |i|
      categories, effects = TEMPLATES.sample(random: rng)
      card(first_id + i, categories, effects.map { |op, opts| fx(op, **opts) })
    end
  end

  def new_battle(seed)
    rng = Random.new(seed)
    pools = { p1: random_pool(rng, 100), p2: random_pool(rng, 200) }
    units = { p1: unit(:p1, rng.rand(400..900)), p2: unit(:p2, rng.rand(400..900), element: :aquos) }
    gate = GateCard.new(name: "Gate", element: :pyrus, bonus: 100)
    BattleSetup.build(units: units, pools: pools, seed: seed, gate: gate)
  end

  it "ends every battle and keeps within the caps, with refills in play" do
    60.times do |seed|
      b = new_battle(seed)
      rng = Random.new(seed + 1000)
      computers = { p1: ComputerPlayer.new(rng: rng), p2: ComputerPlayer.new(rng: rng) }

      steps = 0
      until b.finished?
        seat = b.current_seat
        b.perform(seat, computers[seat].choose(b, seat))
        steps += 1
        _(steps).must_be :<, 300
      end
      _(b.attacks_used.values.max).must_be :<=, MAX_ATTACKS
      _(b.abilities_used.values.max).must_be :<=, MAX_ABILITIES
    end
  end

  it "reproduces the exact same battle from the seed and the recorded moves" do
    60.times do |seed|
      original = new_battle(seed)
      rng = Random.new(seed + 1000)
      computers = { p1: ComputerPlayer.new(rng: rng), p2: ComputerPlayer.new(rng: rng) }
      until original.finished?
        seat = original.current_seat
        original.perform(seat, computers[seat].choose(original, seat))
      end

      rebuilt = new_battle(seed).replay(original.log_entries)

      _(rebuilt.power(:p1)).must_equal original.power(:p1)
      _(rebuilt.power(:p2)).must_equal original.power(:p2)
      _(rebuilt.result.to_h).must_equal original.result.to_h
      _(rebuilt.moves.map(&:voided_by)).must_equal original.moves.map(&:voided_by)
      _(rebuilt.attacks_used).must_equal original.attacks_used
      _(rebuilt.abilities_used).must_equal original.abilities_used
    end
  end

  it "can be loaded part-way and carried on" do
    original = new_battle(7)
    rng = Random.new(1007)
    computers = { p1: ComputerPlayer.new(rng: rng), p2: ComputerPlayer.new(rng: rng) }
    3.times do
      break if original.finished?
      seat = original.current_seat
      original.perform(seat, computers[seat].choose(original, seat))
    end

    loaded = new_battle(7).replay(original.log_entries)
    _(loaded.current_seat).must_equal original.current_seat
    _(loaded.actions_left).must_equal original.actions_left
    _(loaded.hand(:p1).map(&:id)).must_equal original.hand(:p1).map(&:id)
    _(loaded.hand(:p2).map(&:id)).must_equal original.hand(:p2).map(&:id)
  end
end
