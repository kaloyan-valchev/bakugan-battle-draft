require_relative "helper"

describe Ledger do
  def ledger(gate: nil)
    Ledger.new(units: { p1: unit(:p1, 600), p2: unit(:p2, 700) }, gate: gate)
  end

  def move(number, seat, type: :ability, voids: [], warp_to: nil, **gains)
    m = Move.new(number: number, seat: seat, type: type, voids: voids, warp_to: warp_to)
    gains.each { |who, amount| m.contributions << Move::Contribution.new(who, amount) }
    m
  end

  it "adds up the effects that still count" do
    l = ledger
    l.append(move(1, :p2, p1: -100, p2: 100))
    _(l.power(:p1)).must_equal 500
    _(l.power(:p2)).must_equal 800
  end

  it "never lets G-Power go below zero" do
    l = ledger
    l.append(move(1, :p2, p1: -900))
    _(l.power(:p1)).must_equal 0
  end

  it "voids an effect that has been nullified" do
    l = ledger
    l.append(move(1, :p2, p1: -100))
    l.append(move(2, :p1, voids: [1]))
    _(l.find(1).voided_by).must_equal 2
    _(l.power(:p1)).must_equal 600
  end

  it "brings an effect back when its nullifier is itself nullified" do
    l = ledger
    l.append(move(1, :p2, p1: -100))
    l.append(move(2, :p1, voids: [1]))
    l.append(move(3, :p2, voids: [2]))
    _(l.find(2).voided_by).must_equal 3
    _(l.find(1).voided_by).must_be_nil
    _(l.power(:p1)).must_equal 500
  end

  it "voids everything after the chosen point with Time Warp, but not skips" do
    l = ledger
    l.append(move(1, :p1, p1: 100))
    l.append(move(2, :p2, type: :skip))
    l.append(move(3, :p1, p1: 50))
    l.append(move(4, :p1, warp_to: 1))
    _(l.find(1).voided_by).must_be_nil
    _(l.find(2).voided_by).must_be_nil
    _(l.find(3).voided_by).must_equal 4
    _(l.power(:p1)).must_equal 700
  end

  it "lets a Time Warp itself be nullified" do
    l = ledger
    l.append(move(1, :p1, p1: 100))
    l.append(move(2, :p1, warp_to: 0))
    l.append(move(3, :p2, voids: [2]))
    _(l.find(1).voided_by).must_be_nil
    _(l.power(:p1)).must_equal 700
  end

  it "restores an effect that was nullified inside the rewound stretch" do
    l = ledger
    l.append(move(1, :p2, p1: -100))
    l.append(move(2, :p2, type: :skip))
    l.append(move(3, :p1, voids: [1]))
    l.append(move(4, :p2, warp_to: 2))
    _(l.find(3).voided_by).must_equal 4
    _(l.find(1).voided_by).must_be_nil
    _(l.power(:p1)).must_equal 500
  end

  describe "the Gate Card" do
    let(:gate) { GateCard.new(name: "Fire Gate", element: :pyrus, bonus: 100) }

    it "gives its bonus only to matching units, and only once opened" do
      l = Ledger.new(units: { p1: unit(:p1, 600, element: :pyrus), p2: unit(:p2, 700, element: :aquos) },
                     gate: gate)
      _(l.power(:p1)).must_equal 600
      l.append(move(1, :p1, type: :open_gate))
      _(l.power(:p1)).must_equal 700
      _(l.power(:p2)).must_equal 700
    end

    it "is :nullified when voided by a nullify, but :closed when rewound" do
      l = ledger(gate: gate)
      l.append(move(1, :p1, type: :open_gate))
      l.append(move(2, :p2, voids: [1]))
      _(l.gate_state).must_equal :nullified

      l2 = ledger(gate: gate)
      l2.append(move(1, :p1, type: :open_gate))
      l2.append(move(2, :p2, warp_to: 0))
      _(l2.gate_state).must_equal :closed
    end
  end

  it "multiplies together every active halving effect" do
    l = ledger
    m = move(1, :p1)
    m.modifiers << Move::Modifier.new(:p1, 0.5)
    l.append(m)
    _(l.incoming_factor(:p1)).must_equal 0.5
    l.append(move(2, :p2, voids: [1]))
    _(l.incoming_factor(:p1)).must_equal 1.0
  end
end
