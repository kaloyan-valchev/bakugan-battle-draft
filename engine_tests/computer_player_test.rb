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
end
