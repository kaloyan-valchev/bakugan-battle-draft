# A user's seat in one game, with their Life Gauge.
class GamePlayer < ApplicationRecord
  validates(:seat, inclusion: { in: %w[p1 p2] }, uniqueness: { scope: :game_id })
  validates(:life_gauge, numericality: { only_integer: true, greater_than_or_equal_to: 0 })

  belongs_to(:game, class_name: "Game", foreign_key: "game_id")
  belongs_to(:user, class_name: "User", foreign_key: "user_id")

  has_many(:round_players, class_name: "RoundPlayer", foreign_key: "game_player_id")
  has_many(:moves, class_name: "Move", foreign_key: "game_player_id")

  # The engine talks about seats as :p1 and :p2.
  def engine_seat
    seat.to_sym
  end
end
