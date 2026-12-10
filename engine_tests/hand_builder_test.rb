require_relative "helper"
require "json"

describe HandBuilder do
  def pool(attack: 4, defense: 4, spell: 4)
    id = 100
    cards = []
    { attack: attack, defense: defense, spell: spell }.each do |category, count|
      count.times { id += 1; cards << card(id, [category]) }
    end
    cards
  end

  def slot_counts(hand)
    hand.entries.group_by(&:slot).transform_values(&:size)
  end

  it "deals 2 attacks, 2 defenses and 2 spells from a full pool" do
    hand = HandBuilder.build(pool, rng: Random.new(1))
    _(slot_counts(hand)).must_equal({ attack: 2, defense: 2, spell: 2 })
  end

  it "fills a missing spell slot with a defense" do
    hand = HandBuilder.build(pool(spell: 1), rng: Random.new(2))
    _(hand.size).must_equal 6
    _(hand.cards.count { |c| c.primary == :spell }).must_equal 1
    _(hand.cards.count { |c| c.primary == :defense }).must_equal 3
  end

  it "gives a smaller hand when the pool is small" do
    hand = HandBuilder.build(pool(attack: 1, defense: 0, spell: 0), rng: Random.new(3))
    _(hand.size).must_equal 1
  end

  it "holds conditional cards back from the starting hand but keeps them in reserve" do
    conditional = card(50, [:attack], condition_key: :ahead)
    hand = HandBuilder.build(pool + [conditional], rng: Random.new(4))
    _(hand.cards.map(&:id)).wont_include 50
    _(hand.reserve.map(&:id)).must_include 50
  end

  it "always puts a Gate-negating spell in the first hand" do
    negate = card(200, [:spell], [fx(:nullify_gate)])
    30.times do |seed|
      hand = HandBuilder.build(pool + [negate], rng: Random.new(seed))
      _(hand.cards.map(&:id)).must_include 200
      _(hand.size).must_equal 6
    end
  end

  it "treats any card that negates a Gate Card as a spell" do
    negate = card(201, [:attack], [fx(:nullify_gate)], primary: :attack)
    _(negate.spell?).must_equal true
    _(negate.primary).must_equal :attack
  end

  it "brings a fusion ability into the hand next to its base card, outside the 6 slots" do
    base = card(1, [:attack])
    fusion = card(2, [:attack], fusion_of: 1)
    hand = HandBuilder.build([base, fusion, card(3, [:attack])] + pool(attack: 0), rng: Random.new(5))

    _(hand.cards.map(&:id)).must_include 2
    _(hand.entries.find { |e| e.card.id == 2 }.slot).must_equal :extra
    _(hand.size).must_equal 7
    _(hand.reserve.map(&:id)).wont_include 2
  end

  it "never draws a fusion without its base card" do
    base = card(1, [:attack])
    fusion = card(2, [:attack], fusion_of: 1)
    hand = HandBuilder.build([fusion, card(3, [:attack])], rng: Random.new(6))
    _(hand.cards.map(&:id)).wont_include 2
    _(hand.cards.map(&:id)).wont_include base.id
  end

  it "refills a played defense with a defense, then falls back to a spell" do
    hand = HandBuilder.build(pool(attack: 2, defense: 3, spell: 3), rng: Random.new(7))
    first = hand.entries.find { |e| e.slot == :defense }.card
    added = hand.play(first)
    _(added.first.card.primary).must_equal :defense

    second = hand.entries.find { |e| e.slot == :defense }.card
    added = hand.play(second)
    _(added.first.card.primary).must_equal :spell
    _(added.first.slot).must_equal :defense
    _(hand.size).must_equal 6
  end

  it "lets the hand shrink when the reserve is empty" do
    hand = HandBuilder.build(pool(attack: 2, defense: 2, spell: 2), rng: Random.new(8))
    hand.play(hand.cards.first)
    _(hand.size).must_equal 5
  end

  it "shows every ability of a Trap or support piece at once" do
    cards = [card(1, [:attack]), card(2, [:defense]), card(3, [:spell], fusion_of: 1)]
    hand = HandBuilder.everything(cards)
    _(hand.cards.map(&:id).sort).must_equal [1, 2, 3]
    _(hand.reserve).must_be_empty
  end
end

describe "Card#to_h" do
  it "round-trips a card through plain data" do
    original = Card.new(id: 4, name: "Mirror", categories: [:defense, :attack], condition_key: :ahead,
                        unlock_gate_ids: [2], counts_as: 2,
                        effects: [Effect.new(op: :nullify_ability), Effect.new(op: :subtract, amount: 80)])
    copy = Card.from_h(JSON.parse(JSON.generate(original.to_h)))
    _(copy.to_h).must_equal original.to_h
  end
end
