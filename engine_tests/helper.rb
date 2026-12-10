require "minitest/autorun"

require_relative "../lib/bakugan_engine"
Dir[File.join(__dir__, "../lib/bakugan_engine/*.rb")].sort.each { |file| require file }

# Lets the tests say `Battle` instead of `BakuganEngine::Battle`.
include BakuganEngine

# Small builders so each test reads like a rule.
module Factory
  def fx(op, **options)
    Effect.new(op: op, **options)
  end

  def card(id, categories, effects = [], **options)
    Card.new(id: id, name: "card#{id}", categories: categories, effects: effects, **options)
  end

  def unit(seat, power, element: :pyrus, **options)
    Unit.new(id: seat, name: seat.to_s, seat: seat, element: element, base_power: power, **options)
  end

  # A battle with P2 to move first (1 action left), the way a real round opens.
  def battle(p1: 600, p2: 700, p1_element: :pyrus, p2_element: :pyrus,
             p1_hand: [], p2_hand: [], gate: nil, p1_options: {}, **options)
    units = { p1: unit(:p1, p1, element: p1_element, **p1_options),
              p2: unit(:p2, p2, element: p2_element) }
    Battle.new(units: units, hands: { p1: p1_hand, p2: p2_hand }, gate: gate, **options)
  end

  def spare(id = 99)
    card(id, [:spell])
  end
end

class Minitest::Spec
  include Factory
end
