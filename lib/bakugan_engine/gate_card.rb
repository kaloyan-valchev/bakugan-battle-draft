module BakuganEngine
  # The Gate Card in play. Its bonus applies to every unit sharing its element.
  #
  # It can also have effects of its own, which resolve when it is opened, just like the
  # effects of an ability card. By default they act for the player who SET the Gate Card
  # ("self" is the setter, "opponent" is the setter's opponent), whoever opens it. An
  # effect can say `params: { "for" => "opener" }` to act for the player who opens it
  # instead. Nullifying the Gate Card (or Time Warp) takes all of this away again.
  #
  # Gate effects can't nullify, time warp, or bring back cards: only G-Power changes,
  # halving, blocks, detaching, multiplying and reviving units.
  class GateCard
    ALLOWED_OPS = [:add, :subtract, :transfer, :set, :halve_incoming, :block, :detach, :multiply, :revive].freeze

    attr_reader :id, :name, :element, :bonus, :effects, :setter

    # setter: the seat that set it (needed when it has effects)
    def initialize(id: nil, name:, element: nil, bonus: 0, effects: [], setter: nil)
      @id = id
      @name = name
      @element = element&.to_sym
      @bonus = bonus
      @effects = effects
      @setter = setter&.to_sym

      unknown = effects.map(&:op) - ALLOWED_OPS
      raise ArgumentError, "a Gate Card can't use: #{unknown.join(', ')}" unless unknown.empty?
      raise ArgumentError, "a Gate Card with effects needs to know who set it" if effects.any? && @setter.nil?
    end

    # Resolved like a card's effects. A Gate Card is never an attack.
    def attack?
      false
    end

    def to_h
      { id: id, name: name, element: element, bonus: bonus, setter: setter, effects: effects.map(&:to_h) }
    end

    def self.from_h(data)
      data = data.transform_keys(&:to_sym)
      new(id: data[:id], name: data[:name], element: data[:element], bonus: data[:bonus], setter: data[:setter],
          effects: (data[:effects] || []).map { |e| Effect.new(**e.transform_keys(&:to_sym)) })
    end
  end
end
