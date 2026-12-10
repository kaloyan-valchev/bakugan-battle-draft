# One thing a card (or Gate Card, or support piece) does. Effects are copied
# per card, never shared, so editing one card never changes another.
class Effect < ApplicationRecord
  OPERATIONS = %w[add subtract transfer set halve_incoming nullify_ability nullify_gate
                  time_warp block revive detach multiply].freeze
  SIDES = %w[self opponent].freeze
  SCOPES = %w[one all].freeze
  TARGET_KINDS = %w[bakugan trap support_piece any].freeze
  DURATIONS = %w[instant round while_attached].freeze
  NUMERIC_OPERATIONS = %w[add subtract transfer set].freeze

  before_validation(:set_default_side)

  validates(:operation, inclusion: { in: OPERATIONS })
  validates(:side, inclusion: { in: SIDES }, allow_nil: true)
  validates(:target_scope, inclusion: { in: SCOPES })
  validates(:target_kind, inclusion: { in: TARGET_KINDS })
  validates(:duration, inclusion: { in: DURATIONS })
  validate(:exactly_one_owner)
  validate(:numeric_operations_have_an_amount)
  validate(:engine_accepts_the_effect)
  validate(:amounts_are_multiples_of_50)
  validate(:fits_its_owner)

  belongs_to(:ability, class_name: "Ability", foreign_key: "ability_id", optional: true, inverse_of: :effects)
  belongs_to(:gate_card, class_name: "GateCard", foreign_key: "gate_card_id", optional: true, inverse_of: :effects)
  belongs_to(:support_piece, class_name: "SupportPiece", foreign_key: "support_piece_id", optional: true)

  has_many(:active_effects, class_name: "ActiveEffect", foreign_key: "effect_id")

  def to_engine_effect
    BakuganEngine::Effect.new(op: operation, side: side, amount: amount, formula: formula_key.presence,
                              scope: target_scope, params: params)
  end

  private

  def set_default_side
    return if side.present?

    default = BakuganEngine::Effect::DEFAULT_SIDE[operation.to_s.to_sym]
    self.side = default.to_s if default
  end

  def exactly_one_owner
    owners = [ability, gate_card, support_piece].compact.length
    errors.add(:base, "an effect needs exactly one owner") unless owners == 1
  end

  # Fixed G-Power amounts on cards come in multiples of 50. (Amounts worked out in play, like
  # halving, can land on other multiples of 10.)
  def amounts_are_multiples_of_50
    return if amount.nil? || (amount % 50).zero?

    errors.add(:amount, "must be a multiple of 50")
  end

  # A Gate Card only has the effects the engine allows it.
  def fits_its_owner
    return unless gate_card && !BakuganEngine::GateCard::ALLOWED_OPS.include?(operation.to_s.to_sym)

    errors.add(:operation, "can't be used on a Gate Card")
  end

  # Block, revive, detach and multiply say what they mean in `params`; the engine knows
  # which details each one needs, so let it check them when the card is saved.
  def engine_accepts_the_effect
    return unless OPERATIONS.include?(operation) && SIDES.include?(side.presence || "self") && SCOPES.include?(target_scope)

    to_engine_effect
  rescue ArgumentError => error
    errors.add(:params, error.message)
  end

  def numeric_operations_have_an_amount
    return unless NUMERIC_OPERATIONS.include?(operation)

    errors.add(:amount, "or a formula is required") if amount.nil? && formula_key.blank?
  end
end
