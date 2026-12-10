# A catalog entry: a Bakugan or a Trap. Each evolution is its own row.
class Bakugan < ApplicationRecord
  ELEMENTS = %w[pyrus aquos ventus subterra haos darkus].freeze
  KINDS = %w[bakugan trap].freeze

  validates(:name, presence: true)
  validates(:kind, inclusion: { in: KINDS })
  validates(:element, inclusion: { in: ELEMENTS })
  validates(:base_g_power, numericality: { only_integer: true, greater_than: 0 })
  validate(:base_g_power_is_a_multiple_of_50)

  belongs_to(:evolves_from, class_name: "Bakugan", foreign_key: "evolves_from_id", optional: true)
  has_many(:evolutions, class_name: "Bakugan", foreign_key: "evolves_from_id")

  has_many(:abilities, class_name: "Ability", foreign_key: "bakugan_id", dependent: :destroy, inverse_of: :bakugan)

  has_many(:piece_links, class_name: "BakuganSupportPiece", foreign_key: "bakugan_id", dependent: :destroy)
  has_many(:support_pieces, through: :piece_links, source: :support_piece)

  has_many(:owned_bakugans, class_name: "OwnedBakugan", foreign_key: "bakugan_id")

  def trap?
    kind == "trap"
  end

  # Guidelines for the profiles we write (not enforced as validations, so a
  # profile can be built up step by step).
  def profile_problems
    count = abilities.where({ :base_ability_id => nil }).count
    problems = []
    problems << "a Trap needs at least 2 abilities" if trap? && count < 2
    problems << "a main Bakugan should have at least 6 abilities" if !trap? && count < 6
    problems
  end

  private

  def base_g_power_is_a_multiple_of_50
    return if base_g_power.nil? || (base_g_power % 50).zero?

    errors.add(:base_g_power, "must be a multiple of 50")
  end
end
