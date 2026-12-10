# A unit fighting in a round: a main Bakugan, plus a second Bakugan or a Trap.
class RoundUnit < ApplicationRecord
  ROLES = %w[main add_on].freeze
  STATUSES = %w[active defeated].freeze

  validates(:role, inclusion: { in: ROLES })
  validates(:status, inclusion: { in: STATUSES })
  validates(:base_g_power, numericality: { only_integer: true, greater_than: 0 })

  belongs_to(:round_player, class_name: "RoundPlayer", foreign_key: "round_player_id")
  belongs_to(:owned_bakugan, class_name: "OwnedBakugan", foreign_key: "owned_bakugan_id")
  belongs_to(:owned_support_piece, class_name: "OwnedSupportPiece", foreign_key: "owned_support_piece_id", optional: true)

  has_many(:round_abilities, class_name: "RoundAbility", foreign_key: "round_unit_id", dependent: :destroy)
  has_many(:abilities, through: :round_abilities, source: :ability)

  def to_engine_unit(seat)
    piece = owned_support_piece&.support_piece
    BakuganEngine::Unit.new(
      id: id,
      name: owned_bakugan.bakugan.name,
      seat: seat.to_sym,
      element: owned_bakugan.bakugan.element,
      base_power: base_g_power,
      piece_power: piece_g_power,
      incoming_attack_factor: piece ? piece.incoming_attack_factor : 1.0
    )
  end
end
