class Game < ApplicationRecord
  STATUSES = %w[active finished].freeze
  RESULTS = %w[win draw].freeze

  validates(:status, inclusion: { in: STATUSES })
  validates(:result, inclusion: { in: RESULTS }, allow_nil: true)

  belongs_to(:player_one, class_name: "User", foreign_key: "player_one_id")
  belongs_to(:player_two, class_name: "User", foreign_key: "player_two_id")
  belongs_to(:winner, class_name: "User", foreign_key: "winner_id", optional: true)

  has_many(:game_players, class_name: "GamePlayer", foreign_key: "game_id", dependent: :destroy)
  has_many(:rounds, class_name: "Round", foreign_key: "game_id", dependent: :destroy)
  has_many(:captures, class_name: "Capture", foreign_key: "game_id")
end
