# A G-Power change made by a move, with its amount frozen when the card was
# played. It still counts only while its move has not been voided.
class ActiveEffect < ApplicationRecord
  validates(:resolved_amount, numericality: { only_integer: true })

  belongs_to(:move, class_name: "Move", foreign_key: "move_id")
  belongs_to(:effect, class_name: "Effect", foreign_key: "effect_id", optional: true)
  belongs_to(:source_unit, class_name: "RoundUnit", foreign_key: "source_unit_id", optional: true)
  belongs_to(:target_unit, class_name: "RoundUnit", foreign_key: "target_unit_id")
end
