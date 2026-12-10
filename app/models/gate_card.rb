class GateCard < ApplicationRecord
  validates(:name, presence: true)
  validates(:element, inclusion: { in: Bakugan::ELEMENTS }, allow_nil: true)
  validates(:bonus_g_power, numericality: { only_integer: true, greater_than_or_equal_to: 0 })

  has_many(:effects, class_name: "Effect", foreign_key: "gate_card_id", dependent: :destroy, inverse_of: :gate_card)

  # Which support piece levels this Gate Card unlocks.
  has_many(:unlocks, class_name: "GateCardUnlock", foreign_key: "gate_card_id", dependent: :destroy)
  has_many(:unlocked_abilities, through: :unlocks, source: :ability)

  has_many(:owned_gate_cards, class_name: "OwnedGateCard", foreign_key: "gate_card_id")
  has_many(:rounds, class_name: "Round", foreign_key: "gate_card_id")

  def to_engine_gate
    BakuganEngine::GateCard.new(id: id, name: name, element: element, bonus: bonus_g_power)
  end
end
