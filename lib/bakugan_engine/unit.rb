module BakuganEngine
  # A Bakugan (or Trap) fighting in a round.
  class Unit
    attr_reader :id, :name, :seat, :element, :base_power, :piece_power,
                :incoming_attack_factor, :kind

    # piece_power:            G-Power merged in from a support piece
    # incoming_attack_factor: 0.5 for a piece like Battle Crusher that halves attacks
    # kind: :bakugan or :trap (both fight as independent units)
    def initialize(id:, name:, seat:, element:, base_power:, piece_power: 0,
                   incoming_attack_factor: 1.0, kind: :bakugan)
      @id = id
      @kind = kind.to_sym
      @name = name
      @seat = seat
      @element = element&.to_sym
      @base_power = base_power
      @piece_power = piece_power
      @incoming_attack_factor = incoming_attack_factor
    end

    # "Base level": printed G-Power plus the merged piece. Gate bonuses and
    # temporary effects are not part of it.
    def base_level
      base_power + piece_power
    end
  end
end
