module BakuganEngine
  # Named calculations for effects whose amount isn't a fixed number.
  # Each one is worked out once, when the card is played.
  module Formulas
    # self_unit / target_unit: the units the card is played for and aimed at.
    # They default to each seat's main unit, which is all a 1v1 round has.
    def self.call(name, seat:, ledger:, self_unit: nil, target_unit: nil)
      opponent = BakuganEngine.opponent_of(seat)
      mine = self_unit || ledger.unit(seat)
      theirs = target_unit || ledger.unit(opponent)

      case name
      when :to_base_level
        # "transfer until the opponent is back at their base level"
        [ledger.power_of(theirs) - ledger.base_level_of(theirs), 0].max
      when :match_opponent
        # "gain the same G-Power as the opponent"
        [ledger.power_of(theirs) - ledger.power_of(mine), 0].max
      else
        raise ArgumentError, "unknown formula: #{name}"
      end
    end
  end
end
