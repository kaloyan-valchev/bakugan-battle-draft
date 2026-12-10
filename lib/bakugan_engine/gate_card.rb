module BakuganEngine
  # The Gate Card in play. Its bonus applies to every unit sharing its element.
  class GateCard
    attr_reader :name, :element, :bonus

    def initialize(name:, element: nil, bonus: 0)
      @name = name
      @element = element&.to_sym
      @bonus = bonus
    end
  end
end
