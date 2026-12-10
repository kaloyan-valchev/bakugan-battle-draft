require_relative "helper"

describe UnitPairing do
  it "matches highest against highest, so both players can lose some gauge" do
    sides = { p1: [{ id: "bakugan_a", power: 900 }, { id: "trap_a", power: 500 }],
              p2: [{ id: "bakugan_b", power: 800 }, { id: "trap_b", power: 600 }] }
    pairs = UnitPairing.match(sides)

    _(pairs.length).must_equal 2
    _(pairs[0].loser).must_equal :p2
    _(pairs[0].margin).must_equal 100
    _(pairs[1].loser).must_equal :p1
    _(pairs[1].margin).must_equal 100

    settlement = Resolution.settle(pairs, { p1: 500, p2: 500 })
    _(settlement.gauges).must_equal({ p1: 400, p2: 400 })
    _(settlement.game_over).must_equal false
  end

  it "leaves an unpaired unit unopposed" do
    sides = { p1: [{ id: "combined", power: 1400 }],
              p2: [{ id: "x", power: 800 }, { id: "y", power: 600 }] }
    pairs = UnitPairing.match(sides)
    _(pairs.length).must_equal 1
    _(pairs[0].loser).must_equal :p2
    _(pairs[0].margin).must_equal 600
    _(pairs[0].loser_unit).must_equal "x"
  end

  it "costs nothing when a pair is tied" do
    pairs = UnitPairing.match({ p1: [{ id: "a", power: 700 }], p2: [{ id: "b", power: 700 }] })
    _(pairs[0].loser).must_be_nil
    _(Resolution.settle(pairs, { p1: 500, p2: 500 }).gauges).must_equal({ p1: 500, p2: 500 })
  end
end

describe Resolution do
  def result(loser, margin)
    Battle::Result.new(outcome: :win, winner: BakuganEngine.opponent_of(loser),
                       loser: loser, margin: margin, reason: :skip_skip)
  end

  it "takes the margin off the loser's gauge" do
    s = Resolution.settle([result(:p2, 120)], { p1: 500, p2: 500 })
    _(s.gauges).must_equal({ p1: 500, p2: 380 })
    _(s.game_over).must_equal false
    _(s.captured_seats).must_be_empty
  end

  it "doesn't capture at 499" do
    s = Resolution.settle([result(:p2, 499)], { p1: 500, p2: 500 })
    _(s.gauges[:p2]).must_equal 1
    _(s.game_over).must_equal false
  end

  it "ends the game and captures at a margin of 500 or more" do
    s = Resolution.settle([result(:p2, 500)], { p1: 500, p2: 500 })
    _(s.game_over).must_equal true
    _(s.winner).must_equal :p1
    _(s.captured_seats).must_equal [:p2]
  end

  it "ends the game when a gauge runs out" do
    s = Resolution.settle([result(:p1, 80)], { p1: 60, p2: 500 })
    _(s.gauges[:p1]).must_equal 0
    _(s.game_result).must_equal :win
    _(s.winner).must_equal :p2
  end

  it "calls the match a draw when both gauges reach zero together" do
    results = [result(:p1, 60), result(:p2, 70)]
    s = Resolution.settle(results, { p1: 60, p2: 70 })
    _(s.game_result).must_equal :draw
    _(s.winner).must_be_nil
  end
end
