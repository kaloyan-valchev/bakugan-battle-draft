module BakuganEngine
  # The Gate Card in play. Its bonus applies to every unit sharing its element.
  class GateCard
    attr_reader :id, :name, :element, :bonus

    def initialize(id: nil, name:, element: nil, bonus: 0)
      @id = id
      @name = name
      @element = element&.to_sym
      @bonus = bonus
    end
  end
end
