# One individual Bakugan a player owns. Two players can each own a Drago;
# each is its own row, so it is always clear which one gets captured.
class OwnedBakugan < ApplicationRecord
  belongs_to(:owner, class_name: "User", foreign_key: "user_id")
  belongs_to(:original_owner, class_name: "User", foreign_key: "original_owner_id")
  belongs_to(:bakugan, class_name: "Bakugan", foreign_key: "bakugan_id")

  # Each owned support piece is attached to this specific Bakugan, so it
  # changes hands with it.
  has_many(:owned_support_pieces, class_name: "OwnedSupportPiece", foreign_key: "owned_bakugan_id", dependent: :destroy)
  has_many(:captures, class_name: "Capture", foreign_key: "owned_bakugan_id")
  has_many(:round_units, class_name: "RoundUnit", foreign_key: "owned_bakugan_id")

  # The game code always asks the owned copy for its abilities, never the
  # catalog directly. Later, per-player customisation can plug in here without
  # changing anything else.
  def available_abilities
    list = bakugan.abilities.to_a
    owned_support_pieces.each { |owned| list += owned.support_piece.abilities.to_a }
    list
  end

  # Capture: this Bakugan (and with it, its support pieces) moves to the winner.
  def captured_by!(new_owner, game:, margin:)
    transaction do
      Capture.create!({ :owned_bakugan => self, :from_user => owner, :to_user => new_owner,
                        :game => game, :margin => margin })
      update!({ :owner => new_owner })
    end
  end
end
