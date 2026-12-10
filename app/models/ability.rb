# An ability card. It belongs to exactly one Bakugan/Trap or one support piece.
class Ability < ApplicationRecord
  CATEGORIES = %w[attack defense spell].freeze

  validates(:name, presence: true)
  validates(:primary_category, inclusion: { in: CATEGORIES })
  validates(:level, numericality: { only_integer: true, greater_than_or_equal_to: 1 })
  validates(:counts_as, numericality: { only_integer: true, greater_than_or_equal_to: 1 })
  validate(:exactly_one_owner)
  validate(:has_a_category)
  validate(:primary_category_is_one_of_its_categories)
  validate(:gate_negation_is_a_spell)
  validate(:condition_key_is_known)

  belongs_to(:bakugan, class_name: "Bakugan", foreign_key: "bakugan_id", optional: true, inverse_of: :abilities)
  belongs_to(:support_piece, class_name: "SupportPiece", foreign_key: "support_piece_id", optional: true, inverse_of: :abilities)

  # A fusion points at its base ability.
  belongs_to(:base_ability, class_name: "Ability", foreign_key: "base_ability_id", optional: true)
  has_many(:fusions, class_name: "Ability", foreign_key: "base_ability_id")

  has_many(:effects, class_name: "Effect", foreign_key: "ability_id", dependent: :destroy, inverse_of: :ability)

  has_many(:gate_unlocks, class_name: "GateCardUnlock", foreign_key: "ability_id", dependent: :destroy)
  has_many(:unlocking_gate_cards, through: :gate_unlocks, source: :gate_card)

  has_many(:round_abilities, class_name: "RoundAbility", foreign_key: "ability_id")

  def categories
    list = []
    list << :attack if is_attack
    list << :defense if is_defense
    list << :spell if is_spell
    list
  end

  # Is a Gate Card requirement (if any) met in this round? The Gate Card must
  # be the right one, opened, and not nullified. Checked live, so nullifying
  # the Gate Card makes the ability unavailable again.
  def playable_in?(round)
    return true if gate_unlocks.none?

    round.gate_opened && !round.gate_nullified &&
      gate_unlocks.exists?({ :gate_card_id => round.gate_card_id })
  end

  def to_engine_card
    BakuganEngine::Card.new(
      id: id,
      name: name,
      categories: categories,
      primary: primary_category,
      effects: effects.map(&:to_engine_effect),
      counts_as: counts_as,
      fusion_of: base_ability_id,
      condition_key: condition_key.presence,
      unlock_gate_ids: gate_unlocks.map(&:gate_card_id)
    )
  end

  private

  def exactly_one_owner
    owners = [bakugan, support_piece].compact.length
    errors.add(:base, "an ability needs exactly one owner (a Bakugan or a support piece)") unless owners == 1
  end

  def has_a_category
    errors.add(:base, "an ability must be an attack, a defense, or a spell") if categories.empty?
  end

  def primary_category_is_one_of_its_categories
    return unless CATEGORIES.include?(primary_category)

    unless categories.include?(primary_category.to_sym)
      errors.add(:primary_category, "must be one of the card's categories")
    end
  end

  def condition_key_is_known
    return if condition_key.blank? || BakuganEngine::Conditions.known?(condition_key)

    errors.add(:condition_key, "is not a rule the engine knows")
  end

  # Rule: anything that negates a Gate Card is a spell.
  def gate_negation_is_a_spell
    if effects.any? { |e| e.operation == "nullify_gate" } && !is_spell
      errors.add(:is_spell, "must be true for a card that negates a Gate Card")
    end
  end
end
