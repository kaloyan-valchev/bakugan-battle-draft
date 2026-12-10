# A card in a unit's hand or reserve for one round. This is the only hidden
# information in the game: only the owning player may be shown these rows.
class RoundAbility < ApplicationRecord
  STATES = %w[reserve in_hand played].freeze
  SLOTS = %w[attack defense spell extra].freeze

  validates(:state, inclusion: { in: STATES })
  validates(:slot_category, inclusion: { in: SLOTS }, allow_nil: true)

  belongs_to(:round_unit, class_name: "RoundUnit", foreign_key: "round_unit_id")
  belongs_to(:ability, class_name: "Ability", foreign_key: "ability_id")
end
