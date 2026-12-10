module BakuganEngine
  # Turns a card's effects into G-Power changes at the moment it is played.
  # Amounts are worked out now and frozen on the move.
  module EffectResolver
    def self.apply(move, card, seat, ledger)
      opponent = BakuganEngine.opponent_of(seat)

      card.effects.each do |effect|
        case effect.op
        when :add
          who = target_seat(effect, seat)
          move.contributions << Move::Contribution.new(who, amount_for(effect, seat, ledger))
        when :subtract
          who = target_seat(effect, seat)
          amount = harm(amount_for(effect, seat, ledger), who, card, ledger)
          amount = [amount, ledger.power(who)].min
          move.contributions << Move::Contribution.new(who, -amount)
        when :transfer
          amount = harm(amount_for(effect, seat, ledger), opponent, card, ledger)
          amount = [amount, ledger.power(opponent)].min
          move.contributions << Move::Contribution.new(opponent, -amount)
          move.contributions << Move::Contribution.new(seat, amount)
        when :set
          who = target_seat(effect, seat)
          delta = amount_for(effect, seat, ledger) - ledger.power(who)
          delta = -harm(-delta, who, card, ledger) if delta < 0
          move.contributions << Move::Contribution.new(who, delta)
        when :halve_incoming
          move.modifiers << Move::Modifier.new(target_seat(effect, seat), 0.5)
        end
        # :nullify_ability, :nullify_gate and :time_warp are handled by the
        # ledger when the move is appended (they void earlier moves).
      end
    end

    def self.target_seat(effect, seat)
      effect.side == :self ? seat : BakuganEngine.opponent_of(seat)
    end

    def self.amount_for(effect, seat, ledger)
      return Formulas.call(effect.formula, seat: seat, ledger: ledger) if effect.formula

      effect.amount.to_i
    end

    # Attacks that hurt a unit with a halving effect do half, rounded up to the
    # nearest 10. Only numeric amounts are affected, and only for attack cards.
    def self.harm(amount, victim, card, ledger)
      return amount unless card.attack?

      factor = ledger.incoming_factor(victim)
      return amount if factor == 1.0

      (amount * factor / 10.0).ceil * 10
    end
  end
end
