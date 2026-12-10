module BakuganEngine
  # An ability card as the engine sees it.
  class Card
    CATEGORIES = [:attack, :defense, :spell].freeze

    attr_reader :id, :name, :categories, :primary, :effects, :counts_as,
                :fusion_of, :condition_key, :unlock_gate_ids

    # categories:    which roles the card plays at once (a hybrid has several)
    # primary:       the category used when drawing the starting hand
    # counts_as:     how many abilities it uses up (a double ability is 2)
    # fusion_of:     id of the base card, if this is a fusion ability
    # condition_key: names a rule in Conditions; the card has a condition
    # unlock_gate_ids: ids of Gate Cards that unlock this card (empty = no Gate requirement)
    def initialize(id:, name:, categories:, primary: nil, effects: [], counts_as: 1,
                   fusion_of: nil, condition_key: nil, unlock_gate_ids: [])
      @id = id
      @name = name
      @effects = effects
      @counts_as = counts_as
      @fusion_of = fusion_of
      @condition_key = condition_key&.to_sym
      @unlock_gate_ids = Array(unlock_gate_ids)
      if @condition_key && !Conditions.known?(@condition_key)
        raise ArgumentError, "unknown condition: #{@condition_key}"
      end

      @categories = Array(categories).map(&:to_sym)
      @gate_negate = effects.any? { |e| e.op == :nullify_gate }
      # Rule: anything that negates a Gate Card is a spell.
      @categories << :spell if @gate_negate && !@categories.include?(:spell)

      unknown = @categories - CATEGORIES
      raise ArgumentError, "unknown categories: #{unknown}" unless unknown.empty?
      raise ArgumentError, "card needs at least one category" if @categories.empty?

      @primary = (primary || (@gate_negate ? :spell : @categories.first)).to_sym
      raise ArgumentError, "primary must be one of the categories" unless @categories.include?(@primary)
    end

    # Plain data for saving a card with a round, and the way back.
    def to_h
      { id: id, name: name, categories: categories, primary: primary, counts_as: counts_as,
        fusion_of: fusion_of, condition_key: condition_key, unlock_gate_ids: unlock_gate_ids,
        effects: effects.map { |e| { op: e.op, side: e.side, amount: e.amount, formula: e.formula, scope: e.scope } } }
    end

    def self.from_h(data)
      data = data.transform_keys(&:to_sym)
      effects = data[:effects].map { |e| Effect.new(**e.transform_keys(&:to_sym)) }
      new(id: data[:id], name: data[:name], categories: data[:categories], primary: data[:primary],
          effects: effects, counts_as: data[:counts_as], fusion_of: data[:fusion_of],
          condition_key: data[:condition_key], unlock_gate_ids: data[:unlock_gate_ids] || [])
    end

    def attack?
      categories.include?(:attack)
    end

    # Spells defend just like defenses do.
    def defends?
      categories.include?(:defense) || categories.include?(:spell)
    end

    def spell?
      categories.include?(:spell)
    end

    def gate_negate?
      @gate_negate
    end

    def fusion?
      !fusion_of.nil?
    end

    def conditional?
      !condition_key.nil?
    end
  end
end
