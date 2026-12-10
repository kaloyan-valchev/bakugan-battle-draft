require_relative "helper"

describe ComputerPlayer do
  it "answers a threat with a defense that holds, never with a skip" do
    atk = card(1, [:attack], [fx(:subtract, amount: 50)])
    good = card(2, [:defense], [fx(:add, amount: 300)])
    bad_attack = card(3, [:attack], [fx(:subtract, amount: 400)])
    junk = spare(4)

    20.times do |seed|
      b = battle(p1: 600, p2: 700, p1_hand: [good, bad_attack, junk], p2_hand: [atk, spare(98)])
      b.play_ability(:p2, atk)

      choice = ComputerPlayer.new(rng: Random.new(seed)).choose(b, :p1)
      _(choice[:kind]).must_equal :ability
      _(choice[:card].id).must_equal 2
    end
  end

  it "skips safely when it is ahead and nothing threatens it" do
    b = battle(p1: 900, p2: 500, p1_hand: [], p2_hand: [spare(98)])
    b.skip(:p2)
    choice = ComputerPlayer.new(rng: Random.new(1)).choose(b, :p1)
    _(choice[:kind]).must_equal :skip
  end

  it "plays full battles against itself without errors, and every battle ends" do
    templates = [
      [[:attack],  [fx(:subtract, amount: 100)]],
      [[:attack],  [fx(:transfer, amount: 150)]],
      [[:defense], [fx(:add, amount: 200)]],
      [[:defense], [fx(:nullify_ability)]],
      [[:spell],   [fx(:add, amount: 100)]],
      [[:spell],   [fx(:nullify_gate)]],
      [[:defense, :attack], [fx(:nullify_ability), fx(:subtract, amount: 80)]],
      [[:attack],  [fx(:subtract, formula: :match_opponent)]]
    ]
    gate = GateCard.new(name: "Gate", element: :pyrus, bonus: 100)

    100.times do |seed|
      rng = Random.new(seed)
      next_id = 0
      hands = { p1: [], p2: [] }
      hands.each_key do |seat|
        8.times do
          categories, effects = templates.sample(random: rng)
          next_id += 1
          hands[seat] << card(next_id, categories, effects)
        end
      end

      b = Battle.new(units: { p1: unit(:p1, rng.rand(400..900)),
                              p2: unit(:p2, rng.rand(400..900), element: :aquos) },
                     hands: hands, gate: gate)
      computers = { p1: ComputerPlayer.new(rng: rng), p2: ComputerPlayer.new(rng: rng) }

      steps = 0
      until b.finished?
        seat = b.current_seat
        b.perform(seat, computers[seat].choose(b, seat))
        steps += 1
        _(steps).must_be :<, 200
      end

      _(b.result.outcome).must_be :!=, nil
      _(b.attacks_used.values.max).must_be :<=, MAX_ATTACKS
      _(b.abilities_used.values.max).must_be :<=, MAX_ABILITIES
    end
  end

  describe "when it cannot avoid losing" do
    def threatened_battle(hand)
      atk = card(1, [:attack], [fx(:subtract, amount: 300)])
      b = battle(p1: 600, p2: 700, p1_hand: hand, p2_hand: [atk, spare(98)])
      b.play_ability(:p2, atk)   # P1 is left at 300 against 700
      b
    end

    it "prefers a tie to a loss" do
      tie = card(2, [:defense], [fx(:add, amount: 400)])
      weak = card(3, [:defense], [fx(:add, amount: 50)])
      10.times do |seed|
        b = threatened_battle([tie, weak])
        choice = ComputerPlayer.new(rng: Random.new(seed)).choose(b, :p1)
        _(choice[:card]&.id).must_equal 2
      end
    end

    it "takes the smallest loss, rather than a skip or a hopeless card" do
      small = card(2, [:defense], [fx(:add, amount: 50)])
      bigger = card(3, [:defense], [fx(:add, amount: 150)])
      10.times do |seed|
        b = threatened_battle([small, bigger])
        choice = ComputerPlayer.new(rng: Random.new(seed)).choose(b, :p1)
        _(choice[:card]&.id).must_equal 3
      end
    end
  end

  it "does not skip when that lets the opponent end the battle by skipping back" do
    b = battle(p1: 600, p2: 700, p1_hand: [spare(1), spare(2)], p2_hand: [spare(98)])
    b.skip(:p2)
    b.play_ability(:p1, spare(1))   # P1 is behind, with one action left

    10.times do |seed|
      choice = ComputerPlayer.new(rng: Random.new(seed)).choose(b, :p1)
      _(choice[:kind]).must_equal :ability
    end
  end

  it "never looks at the opponent's hand" do
    b = battle(p1: 600, p2: 700, p1_hand: [spare(1)], p2_hand: [])
    b.skip(:p2)

    # In the real battle, playing P1's last card leaves nobody with a card, so it ends.
    real = b.deep_copy
    real.play_ability(:p1, spare(1))
    _(real.finished?).must_equal true

    # The computer's masked view doesn't know P2's hand is empty, so it isn't told.
    masked = b.masked_for(:p1)
    masked.play_ability(:p1, spare(1))
    _(masked.finished?).must_equal false
    _(b.hand(:p2)).must_be_empty
  end
end

describe "computer players with a Trap or second Bakugan each" do
  it "play full rounds without errors, and every round ends" do
    templates = [
      [[:attack],  [fx(:subtract, amount: 100)]],
      [[:attack],  [fx(:transfer, amount: 150)]],
      [[:attack],  [fx(:subtract, amount: 80, scope: :all)]],
      [[:defense], [fx(:add, amount: 200)]],
      [[:defense], [fx(:nullify_ability)]],
      [[:spell],   [fx(:add, amount: 100)]],
      [[:defense, :attack], [fx(:nullify_ability), fx(:subtract, amount: 80)]]
    ]

    60.times do |seed|
      rng = Random.new(seed)
      next_id = 0
      pool = lambda do |count|
        Array.new(count) do
          categories, effects = templates.sample(random: rng)
          next_id += 1
          card(next_id, categories, effects)
        end
      end

      add_ons = BakuganEngine::SEATS.to_h do |seat|
        kind = rng.rand < 0.5 ? :trap : :bakugan
        [seat, AddOn.new(unit: Unit.new(id: :"#{seat}_add", name: "add", seat: seat, element: :pyrus,
                                        base_power: rng.rand(300..600), kind: kind),
                         hand: pool.call(3))]
      end
      b = Battle.new(units: { p1: unit(:p1, rng.rand(500..900)), p2: unit(:p2, rng.rand(500..900)) },
                     hands: { p1: pool.call(6), p2: pool.call(6) }, add_ons: add_ons)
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
      b.outcomes.each { |o| _(o.margin).must_be :>, 0 }
    end
  end
end

describe "ComputerPlayer playing for advantage" do
  it "prefers a play that puts it further ahead over skipping, when nothing is at stake" do
    boost = card(1, [:spell], [fx(:add, amount: 200)])
    b = battle(p1: 600, p2: 700, p1_hand: [boost, spare(2)], p2_hand: [spare(98)])
    b.skip(:p2)
    10.times do |seed|
      choice = ComputerPlayer.new(rng: Random.new(seed)).choose(b, :p1)
      _(choice[:card]&.id).must_equal 1
    end
  end

  it "still plays a legal move when the other player has set a face-down Gate Card" do
    g = GateCard.new(id: 1, name: "G", element: :pyrus, bonus: 500, setter: :p2)
    b = battle(p1: 600, p2: 700, gate: g, p1_hand: [spare(1), spare(2)], p2_hand: [spare(98)])
    b.skip(:p2)
    choice = ComputerPlayer.new(rng: Random.new(1)).choose(b, :p1)
    _(b.options(:p1)).must_include choice
  end
end
