# Battle Gear or Mobile Assault. It merges its G-Power into its Bakugan and
# has no independent attack or defense.
class SupportPiece < ApplicationRecord
  KINDS = %w[battle_gear mobile_assault].freeze
  COLORS = %w[gold silver bronze].freeze   # stored, but they do nothing yet

  validates(:name, presence: true)
  validates(:kind, inclusion: { in: KINDS })
  validates(:color, inclusion: { in: COLORS }, allow_nil: true)
  validates(:base_g_power, numericality: { only_integer: true, greater_than_or_equal_to: 0 })
  validate(:base_g_power_is_a_multiple_of_50)

  has_many(:bakugan_links, class_name: "BakuganSupportPiece", foreign_key: "support_piece_id", dependent: :destroy)
  has_many(:bakugans, through: :bakugan_links, source: :bakugan)

  has_many(:abilities, class_name: "Ability", foreign_key: "support_piece_id", dependent: :destroy, inverse_of: :support_piece)
  has_many(:built_in_effects, class_name: "Effect", foreign_key: "support_piece_id", dependent: :destroy)

  has_many(:owned_support_pieces, class_name: "OwnedSupportPiece", foreign_key: "support_piece_id")

  # The piece as the engine sees it: its power, its built-in effects (like
  # halving) and every ability it carries.
  def to_engine_piece
    BakuganEngine::SupportPiece.new(
      id: id,
      name: name,
      power: base_g_power,
      effects: built_in_effects.map(&:to_engine_effect),
      cards: abilities.includes(:effects, :gate_unlocks).order(:id).map(&:to_engine_card)
    )
  end

  # 0.5 for a piece like Battle Crusher that halves incoming attacks, else 1.0.
  def incoming_attack_factor
    halvings = built_in_effects.where({ :operation => "halve_incoming" }).count
    0.5**halvings
  end

  private

  def base_g_power_is_a_multiple_of_50
    return if base_g_power.nil? || (base_g_power % 50).zero?

    errors.add(:base_g_power, "must be a multiple of 50")
  end
end
