# The history of Bakugan changing hands.
class Capture < ApplicationRecord
  belongs_to(:owned_bakugan, class_name: "OwnedBakugan", foreign_key: "owned_bakugan_id")
  belongs_to(:from_user, class_name: "User", foreign_key: "from_user_id")
  belongs_to(:to_user, class_name: "User", foreign_key: "to_user_id")
  belongs_to(:game, class_name: "Game", foreign_key: "game_id")

  validates(:margin, numericality: { only_integer: true, greater_than_or_equal_to: BakuganEngine::CAPTURE_MARGIN })
end
