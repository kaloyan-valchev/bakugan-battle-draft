module BakuganEngine
  # Card conditions. Each card names its own rule with a condition_key; keys
  # are added here one at a time as cards need them.
  module Conditions
    def self.met?(key, battle, seat)
      opponent = BakuganEngine.opponent_of(seat)

      case key
      when :opponent_over_400
        battle.power(opponent) > 400
      when :ahead
        battle.power(seat) > battle.power(opponent)
      when :behind
        battle.power(seat) < battle.power(opponent)
      else
        raise ArgumentError, "unknown condition: #{key}"
      end
    end
  end
end
