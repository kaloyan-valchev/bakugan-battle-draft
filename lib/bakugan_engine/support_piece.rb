module BakuganEngine
  # A Battle Gear or Mobile Assault waiting to be brought in. It has no attack or
  # defense of its own: bringing it in costs 1 action, merges its G-Power into its
  # Bakugan, applies its built-in effects (like Battle Crusher's halving), and
  # adds its ability cards to the hand as extras.
  class SupportPiece
    attr_reader :id, :name, :power, :effects, :cards

    def initialize(id:, name:, power: 0, effects: [], cards: [])
      @id = id
      @name = name
      @power = power
      @effects = effects
      @cards = cards
    end

    # Built-in effects are resolved like a card's effects, and are never an attack.
    def attack?
      false
    end

    def to_h
      { id: id, name: name, power: power, cards: cards.map(&:to_h),
        effects: effects.map { |e| { op: e.op, side: e.side, amount: e.amount, formula: e.formula, scope: e.scope } } }
    end

    def self.from_h(data)
      data = data.transform_keys(&:to_sym)
      new(id: data[:id], name: data[:name], power: data[:power],
          effects: data[:effects].map { |e| Effect.new(**e.transform_keys(&:to_sym)) },
          cards: data[:cards].map { |c| Card.from_h(c) })
    end
  end
end
