class GateCard < ApplicationRecord
  validates(:name, presence: true)
  validates(:element, inclusion: { in: Bakugan::ELEMENTS }, allow_nil: true)
  validates(:bonus_g_power, numericality: { only_integer: true, greater_than_or_equal_to: 0 })
  validate(:bonus_is_a_multiple_of_50)

  has_many(:effects, class_name: "Effect", foreign_key: "gate_card_id", dependent: :destroy, inverse_of: :gate_card)

  # Which support piece levels this Gate Card unlocks.
  has_many(:unlocks, class_name: "GateCardUnlock", foreign_key: "gate_card_id", dependent: :destroy)
  has_many(:unlocked_abilities, through: :unlocks, source: :ability)

  has_many(:owned_gate_cards, class_name: "OwnedGateCard", foreign_key: "gate_card_id")
  has_many(:rounds, class_name: "Round", foreign_key: "gate_card_id")

  # setter: the seat (:p1 or :p2) of the player who set it. Needed when it has effects, since
  # they act for the setter.
  def to_engine_gate(setter: nil)
    BakuganEngine::GateCard.new(id: id, name: name, element: element, bonus: bonus_g_power,
                                effects: effects.map(&:to_engine_effect), setter: setter)
  end

  private

  def bonus_is_a_multiple_of_50
    return if bonus_g_power.nil? || (bonus_g_power % 50).zero?

    errors.add(:bonus_g_power, "must be a multiple of 50")
  end
end
