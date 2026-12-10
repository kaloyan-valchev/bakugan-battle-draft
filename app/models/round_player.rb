# One player's counters for one round.
class RoundPlayer < ApplicationRecord
  validates(:attacks_used, numericality: { only_integer: true, greater_than_or_equal_to: 0 })
  validates(:abilities_used, numericality: { only_integer: true, greater_than_or_equal_to: 0 })
  validates(:actions_left, numericality: { only_integer: true, greater_than_or_equal_to: 0 })

  belongs_to(:round, class_name: "Round", foreign_key: "round_id")
  belongs_to(:game_player, class_name: "GamePlayer", foreign_key: "game_player_id")

  has_many(:round_units, class_name: "RoundUnit", foreign_key: "round_player_id", dependent: :destroy)
end
