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
  #   :block           stops a player from doing something for a while (see below)
  #   :revive          brings back a used card, or a defeated unit (see below)
  #   :detach          removes a support piece from the unit wearing it
  #   :multiply        multiplies an earlier ability's numbers, or a unit's G-Power
  #
  # `amount` is a fixed number. `formula` names a calculation instead
  # (see Formulas), for amounts that depend on the situation.
  #
  # Any effect on a Gate Card may add `for`: "setter" (default) or "opener", saying whose
  # side "self" is when the Gate Card is opened.
  #
  # The last four are open-ended, so each card says exactly what it means with `params`
  # (plain keys, so it can be saved as JSON):
  #
  #   block    what:      one or more of "abilities", "attacks", "defenses", "spells",
  #                       "gate" (opening the Gate Card), "bring_in", "throw", "combine"
  #            lasts:     a number of the blocked player's actions (default 1), or "round"
  #            condition: optional Conditions key; the block only bites while it holds,
  #                       judged from the blocked player's point of view ("ahead" = they are)
  #            side:      :opponent (default) blocks the other player
  #   revive   what:      "card" (put a used card of yours back in hand) or "unit" (bring back
  #                       your latest defeated unit; `amount` sets its G-Power, else its base level)
  #            pick:      for "card": "last" (default), the most recently played one
  #            category:  for "card": only an "attack", "defense" or "spell"
  #   detach   which:     "support_piece" (the only kind so far). It loses its G-Power and its
  #                       cards for the rest of the round.
  #   multiply of:        "own_last" or "opponent_last" (that ability's G-Power changes are
  #                       multiplied), or "power" (a unit's current G-Power is multiplied)
  #            factor:    the multiplier (default 2)
  #            reflect:   true turns the copied changes round, so they land on the other side
  class Effect
    OPS = [:add, :subtract, :transfer, :set, :halve_incoming,
           :nullify_ability, :nullify_gate, :time_warp,
           :block, :revive, :detach, :multiply].freeze

    DEFAULT_SIDE = {
      add: :self, subtract: :opponent, set: :opponent, halve_incoming: :self,
      block: :opponent, detach: :opponent, revive: :self, multiply: :self
    }.freeze

    SCOPES = [:one, :all].freeze

    BLOCK_WHAT = %w[abilities attacks defenses spells gate bring_in throw combine].freeze
    REVIVE_WHAT = %w[card unit].freeze
    MULTIPLY_OF = %w[own_last opponent_last power].freeze
    FOR = %w[setter opener].freeze

    attr_reader :op, :side, :amount, :formula, :scope, :params

    # scope: :one acts on one unit (the chosen target), :all acts on every unit on that side
    def initialize(op:, side: nil, amount: nil, formula: nil, scope: :one, params: nil)
      @op = op.to_sym
      raise ArgumentError, "unknown effect op: #{op}" unless OPS.include?(@op)

      @side = (side || DEFAULT_SIDE[@op])&.to_sym
      @amount = amount
      @formula = formula&.to_sym
      @scope = (scope || :one).to_sym
      raise ArgumentError, "unknown effect scope: #{scope}" unless SCOPES.include?(@scope)

      @params = normalise_params(params)
      validate_params!
    end

    def param(key, default = nil)
      params.fetch(key.to_s, default)
    end

    def to_h
      { op: op, side: side, amount: amount, formula: formula, scope: scope, params: params }
    end

    private

    def normalise_params(raw)
      (raw || {}).to_h.transform_keys(&:to_s).freeze
    end

    def validate_params!
      raise ArgumentError, "`for` must be setter or opener" unless FOR.include?(param(:for, "setter"))

      case op
      when :block
        raise ArgumentError, "block needs a `what`" if what_list.empty?

        unknown = what_list - BLOCK_WHAT
        raise ArgumentError, "unknown block target: #{unknown.join(', ')}" unless unknown.empty?

        lasts = param(:lasts, 1)
        valid = lasts == "round" || (lasts.is_a?(Integer) && lasts >= 1)
        raise ArgumentError, "block `lasts` must be a number of actions or \"round\"" unless valid

        condition = param(:condition)
        raise ArgumentError, "unknown condition: #{condition}" if condition && !Conditions.known?(condition)
      when :revive
        raise ArgumentError, "revive `what` must be card or unit" unless REVIVE_WHAT.include?(param(:what))
        raise ArgumentError, "revive `pick` must be last" unless param(:pick, "last") == "last"

        category = param(:category)
        raise ArgumentError, "unknown revive category: #{category}" if category && !Card::CATEGORIES.include?(category.to_sym)
      when :detach
        raise ArgumentError, "detach `which` must be support_piece" unless param(:which, "support_piece") == "support_piece"
      when :multiply
        raise ArgumentError, "multiply `of` must be one of #{MULTIPLY_OF.join(', ')}" unless MULTIPLY_OF.include?(param(:of))
        raise ArgumentError, "multiply `factor` must be a number" unless param(:factor, 2).is_a?(Numeric)
        raise ArgumentError, "only the opponent's last ability can be reflected" if param(:reflect, false) && param(:of) != "opponent_last"
      end
    end

    def what_list
      Array(param(:what)).map(&:to_s)
    end

    public

    def block_targets
      what_list
    end
  end
end
