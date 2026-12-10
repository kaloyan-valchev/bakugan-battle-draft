# One round = one battle.
class Round < ApplicationRecord
  STATUSES = %w[active finished].freeze

  validates(:number, numericality: { only_integer: true, greater_than: 0 }, uniqueness: { scope: :game_id })
  validates(:status, inclusion: { in: STATUSES })

  belongs_to(:game, class_name: "Game", foreign_key: "game_id")
  belongs_to(:setter, class_name: "GamePlayer", foreign_key: "setter_id")
  belongs_to(:gate_card, class_name: "GateCard", foreign_key: "gate_card_id", optional: true)

  has_many(:round_players, class_name: "RoundPlayer", foreign_key: "round_id", dependent: :destroy)
  has_many(:moves, class_name: "Move", foreign_key: "round_id", dependent: :destroy)

  # Changes whenever something happens that a waiting player's screen should show.
  def change_token
    "#{moves.maximum(:number)}-#{status}"
  end
end
