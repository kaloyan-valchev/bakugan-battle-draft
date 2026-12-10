require_relative "helper"
require "json"

describe "support pieces" do
  def attack(id, amount)
    card(id, [:attack], [fx(:subtract, amount: amount)])
  end

  def gear(power: 100, effects: [], cards: [])
    SupportPiece.new(id: 1, name: "Gear", power: power, effects: effects, cards: cards)
  end

  def duel(p1_gear: nil, p2_gear: nil, **options)
    battle(supports: { p1: p1_gear, p2: p2_gear }.compact, **options)
  end

  it "merges its power when brought in, for 1 action and no cap" do
    b = duel(p1_gear: gear(power: 120), p1_hand: [spare(1)], p2_hand: [spare(2)])
    b.skip(:p2)
    _(b.power(:p1)).must_equal 600
    b.bring_in(:p1)
    _(b.power(:p1)).must_equal 720
    _(b.actions_left).must_equal 1
    _(b.abilities_used[:p1]).must_equal 0
    _(b.attacks_used[:p1]).must_equal 0
  end

  it "can only be brought in once, and only if the seat has one" do
    b = duel(p1_gear: gear, p1_hand: [spare(1)], p2_hand: [spare(2)])
    b.skip(:p2)
    b.bring_in(:p1)
    _ { b.bring_in(:p1) }.must_raise IllegalMove
    _ { duel(p2_hand: [spare(2)]).bring_in(:p2) }.must_raise IllegalMove
  end

  it "counts as a defense when the totals end above the attacker" do
    b = duel(p1: 600, p2: 700, p1_gear: gear(power: 200), p1_hand: [spare(1)], p2_hand: [attack(2, 150), spare(98)])
    b.play_ability(:p2, attack(2, 150))        # P1 600 -> 450, P2 700: a threat
    b.bring_in(:p1)                            # 450 + 200 = 650... still behind
    _(b.result.winner).must_equal :p2

    b = duel(p1: 600, p2: 700, p1_gear: gear(power: 300), p1_hand: [spare(1)], p2_hand: [attack(2, 150), spare(98)])
    b.play_ability(:p2, attack(2, 150))
    b.bring_in(:p1)                            # 450 + 300 = 750 > 700
    _(b.finished?).must_equal false
  end

  it "halves the attack that prompted it when it carries a halving effect" do
    crusher = gear(power: 100, effects: [fx(:halve_incoming)])
    b = duel(p1: 800, p2: 700, p1_gear: crusher, p1_hand: [spare(1)], p2_hand: [attack(2, 300), spare(98)])
    b.play_ability(:p2, attack(2, 300))        # P1 800 -> 500, behind 700
    b.bring_in(:p1)                            # +100 power, 300 halved to 150: 800 + 100 - 150 = 750
    _(b.power(:p1)).must_equal 750
    _(b.finished?).must_equal false
  end

  it "halves the attacker's gain too when the pending attack was a transfer" do
    crusher = gear(power: 0, effects: [fx(:halve_incoming)])
    b = duel(p1: 800, p2: 700, p1_gear: crusher, p1_hand: [spare(1)],
             p2_hand: [card(2, [:attack], [fx(:transfer, amount: 200)]), spare(98)])
    b.play_ability(:p2, card(2, [:attack], [fx(:transfer, amount: 200)]))   # P1 600, P2 900
    b.bring_in(:p1)                                                          # transfer becomes 100
    _(b.power(:p1)).must_equal 700
    _(b.power(:p2)).must_equal 800
  end

  it "keeps halving later attacks while it is in play" do
    crusher = gear(power: 0, effects: [fx(:halve_incoming)])
    b = duel(p1: 800, p2: 700, p1_gear: crusher, p1_hand: [spare(1)], p2_hand: [attack(2, 300), spare(98)])
    b.skip(:p2)
    b.bring_in(:p1)
    b.skip(:p1)
    b.play_ability(:p2, attack(2, 300))
    _(b.power(:p1)).must_equal 650
  end

  it "adds its ability cards to the hand only once it is in" do
    extra = card(7, [:defense], [fx(:add, amount: 100)])
    b = duel(p1_gear: gear(cards: [extra]), p1_hand: [spare(1)], p2_hand: [spare(2)])
    _(b.hand(:p1).map(&:id)).must_equal [1]
    b.skip(:p2)
    b.bring_in(:p1)
    _(b.hand(:p1).map(&:id)).must_equal [1, 7]
    _(b.playable?(:p1, extra)).must_equal true
  end

  it "loses its power and cards if a Time Warp sends it away" do
    extra = card(7, [:defense], [fx(:add, amount: 100)])
    warp = card(5, [:spell], [fx(:time_warp)])
    b = duel(p1_gear: gear(power: 150, cards: [extra]), p1_hand: [spare(1)], p2_hand: [warp, spare(98)])
    b.skip(:p2)
    b.bring_in(:p1)                        # move 2
    b.skip(:p1)
    b.play_ability(:p2, warp, warp_to: 1)  # rewinds to just after move 1: the bring-in is voided
    _(b.power(:p1)).must_equal 600
    _(b.playable?(:p1, extra)).must_equal false
    _ { b.bring_in(:p1) }.must_raise IllegalMove     # one add-on per round, even a voided one
  end

  it "keeps the battle alive while a piece could still be brought in" do
    b = duel(p1_gear: gear, p1_hand: [], p2_hand: [])
    b.skip(:p2)
    _(b.finished?).must_equal false
    b.bring_in(:p1)
    _(b.finished?).must_equal true
    _(b.result.reason).must_equal :caps_exhausted
  end

  it "rebuilds the same battle when replayed from its log" do
    extra = card(7, [:defense], [fx(:add, amount: 100)])
    make = -> { duel(p1_gear: gear(power: 120, cards: [extra]), p1_hand: [spare(1)], p2_hand: [spare(2), spare(3)]) }
    b = make.call
    b.skip(:p2)
    b.bring_in(:p1)
    b.play_ability(:p1, extra)
    copy = make.call.replay(b.log_entries)
    _(copy.power(:p1)).must_equal b.power(:p1)
    _(copy.log_entries).must_equal b.log_entries
  end

  it "is serialised and restored as plain data" do
    piece = SupportPiece.new(id: 3, name: "Crusher", power: 80, effects: [fx(:halve_incoming)],
                             cards: [card(7, [:defense], [fx(:add, amount: 100)], unlock_gate_ids: [2])])
    copy = SupportPiece.from_h(JSON.parse(JSON.generate(piece.to_h)))
    _(copy.to_h).must_equal piece.to_h
  end
end
