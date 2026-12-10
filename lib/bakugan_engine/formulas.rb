module BakuganEngine
  # Named calculations for effects whose amount isn't a fixed number.
  # Each one is worked out once, when the card is played.
  module Formulas
    def self.call(name, seat:, ledger:)
      opponent = BakuganEngine.opponent_of(seat)

      case name
      when :to_base_level
        # "transfer until the opponent is back at their base level"
        [ledger.power(opponent) - ledger.unit(opponent).base_level, 0].max
      when :match_opponent
        # "gain the same G-Power as the opponent"
        [ledger.power(opponent) - ledger.power(seat), 0].max
      else
        raise ArgumentError, "unknown formula: #{name}"
      end
    end
  end
end
