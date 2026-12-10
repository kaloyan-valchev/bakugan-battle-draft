# Join table: a Gate Card unlocking a higher-level ability.
class GateCardUnlock < ApplicationRecord
  belongs_to(:gate_card, class_name: "GateCard", foreign_key: "gate_card_id")
  belongs_to(:ability, class_name: "Ability", foreign_key: "ability_id")

  validates(:ability_id, uniqueness: { scope: :gate_card_id })
end
