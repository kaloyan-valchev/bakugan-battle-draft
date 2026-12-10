module BakuganEngine
  # One thing an ability card does.
  #
  #   :add             adds `amount` G-Power to a unit
  #   :subtract        removes `amount` G-Power from a unit
  #   :transfer        moves `amount` from the opponent to the player
  #   :set             sets a unit's G-Power to `amount`
  #   :halve_incoming  halves the numeric amount of attacks aimed at a unit (ongoing)
  #   :nullify_ability voids the opponent's ability it is played against
  #   :nullify_gate    voids the opened Gate Card
  #   :time_warp       voids every ability / Gate opening after a chosen point
  #
  # `amount` is a fixed number. `formula` names a calculation instead
  # (see Formulas), for amounts that depend on the situation.
  class Effect
    OPS = [:add, :subtract, :transfer, :set, :halve_incoming,
           :nullify_ability, :nullify_gate, :time_warp].freeze

    DEFAULT_SIDE = {
      add: :self, subtract: :opponent, set: :opponent, halve_incoming: :self
    }.freeze

    SCOPES = [:one, :all].freeze

    attr_reader :op, :side, :amount, :formula, :scope

    # scope: :one acts on one unit (the chosen target), :all acts on every unit on that side
    def initialize(op:, side: nil, amount: nil, formula: nil, scope: :one)
      @op = op.to_sym
      raise ArgumentError, "unknown effect op: #{op}" unless OPS.include?(@op)

      @side = (side || DEFAULT_SIDE[@op])&.to_sym
      @amount = amount
      @formula = formula&.to_sym
      @scope = (scope || :one).to_sym
      raise ArgumentError, "unknown effect scope: #{scope}" unless SCOPES.include?(@scope)
    end
  end
end
