module BakuganEngine
  # Turns a card's effects into G-Power changes at the moment it is played.
  # Amounts are worked out now and frozen on the move.
  #
  # Who an effect lands on:
  #   side :self      -> the unit the card is played for (or every own unit if scope is :all)
  #   side :opponent  -> the chosen target unit (or every opposing unit if scope is :all)
  module EffectResolver
    # Context for one play: which units are involved.
    #   self_unit / target_unit: the units the card is played for and aimed at
    #   own_units / their_units: every unit still in the fight on each side
    Context = Struct.new(:self_unit, :target_unit, :own_units, :their_units, keyword_init: true)

    def self.apply(move, card, seat, ledger, context = nil)
      opponent = BakuganEngine.opponent_of(seat)
      context ||= default_context(seat, ledger)

      card.effects.each do |effect|
        case effect.op
        when :add
          units_for(effect, context).each do |unit|
            move.contributions << contribution(unit, amount_for(effect, seat, ledger, context))
          end
        when :subtract
          units_for(effect, context).each do |unit|
            amount = harm(amount_for(effect, seat, ledger, context, unit), unit, card, ledger)
            amount = [amount, ledger.power_of(unit)].min
            move.contributions << contribution(unit, -amount)
          end
        when :transfer
          victims = effect.scope == :all ? context.their_units : [context.target_unit]
          victims.each do |victim|
            amount = harm(amount_for(effect, seat, ledger, context, victim), victim, card, ledger)
            amount = [amount, ledger.power_of(victim)].min
            link = move.contributions.length + 1
            move.contributions << contribution(victim, -amount, link)
            move.contributions << contribution(context.self_unit, amount, link)
          end
        when :set
          units_for(effect, context).each do |unit|
            delta = amount_for(effect, seat, ledger, context, unit) - ledger.power_of(unit)
            delta = -harm(-delta, unit, card, ledger) if delta < 0
            move.contributions << contribution(unit, delta)
          end
        when :halve_incoming
          units_for(effect, context).each do |unit|
            move.modifiers << Move::Modifier.new(unit.seat, 0.5, unit.id)
          end
        when :block
          blocked = effect.side == :self ? seat : opponent
          move.blocks << Move::Block.new(blocked, effect.block_targets, effect.param(:lasts, 1),
                                         effect.param(:condition)&.to_sym)
        when :detach
          target = effect.side == :self ? seat : opponent
          move.detaches << target if ledger.piece_active?(target)
        when :multiply
          multiply(move, effect, seat, ledger, context)
        end
        # :nullify_ability, :nullify_gate and :time_warp are handled by the ledger when
        # the move is appended (they void earlier moves). :revive needs the hands, so
        # the battle handles it after this.
      end
    end

    # Multiplying: either an earlier ability's G-Power changes (its own or the opponent's),
    # or a unit's current G-Power. The extra amounts are recorded on this move, so voiding
    # this move takes the multiplication away again.
    def self.multiply(move, effect, seat, ledger, context)
      factor = effect.param(:factor, 2)

      if effect.param(:of) == "power"
        units_for(effect, context).each do |unit|
          delta = round_to_ten(ledger.power_of(unit) * (factor - 1))
          move.contributions << contribution(unit, delta) unless delta.zero?
        end
        return
      end

      owner = effect.param(:of) == "own_last" ? seat : BakuganEngine.opponent_of(seat)
      earlier = ledger.moves.reverse.find do |m|
        m.number < move.number && m.type == :ability && m.seat == owner && ledger.active?(m) && m.contributions.any?
      end
      return unless earlier

      if effect.param(:reflect, false)
        # Turned round: each change is undone where it landed, and lands `factor` times
        # over on the other side instead (a hit on me hits the attacker's unit).
        attacker_unit = ledger.unit_by_id(earlier.unit_id) || ledger.unit(earlier.seat)
        earlier.contributions.each do |c|
          move.contributions << Move::Contribution.new(c.seat, -c.amount, c.unit_id)
          mirrored = round_to_ten(factor * c.amount)
          landing = c.seat == earlier.seat ? context.self_unit : attacker_unit
          move.contributions << contribution(landing, mirrored) unless mirrored.zero?
        end
        return
      end

      earlier.contributions.each do |c|
        extra = round_to_ten((factor - 1) * c.amount)
        next if extra.zero?

        move.contributions << Move::Contribution.new(c.seat, extra, c.unit_id)
      end
    end

    def self.round_to_ten(number)
      (number / 10.0).round * 10
    end

    # A 1v1 round (or a play with no choices): main unit against main unit.
    def self.default_context(seat, ledger)
      mine = ledger.unit(seat)
      theirs = ledger.unit(BakuganEngine.opponent_of(seat))
      Context.new(self_unit: mine, target_unit: theirs, own_units: [mine], their_units: [theirs])
    end

    def self.contribution(unit, amount, link = nil)
      Move::Contribution.new(unit.seat, amount, unit.id, link)
    end

    def self.units_for(effect, context)
      if effect.side == :self
        effect.scope == :all ? context.own_units : [context.self_unit]
      else
        effect.scope == :all ? context.their_units : [context.target_unit]
      end
    end

    # Bringing in a piece with a halving effect also halves the attack that is
    # waiting for an answer ("Battle Crusher halves the attack that prompted it").
    # The attack's own amounts stay frozen in the log; the softening is recorded as
    # extra contributions on the bring-in move, so voiding that move restores the attack.
    def self.soften_pending_attack(move, support, wearer, pending, ledger)
      return unless pending && pending.card&.attack? && ledger.active?(pending)

      factor = support.effects.count { |e| e.op == :halve_incoming && e.side == :self }
      return if factor.zero?

      scale = 0.5**factor
      attacker = pending.seat
      pending.contributions.select { |c| c.seat == wearer.seat && c.amount < 0 && same_unit?(c, wearer, ledger) }.each do |hit|
        harm = -hit.amount
        softened = (harm * scale / 10.0).ceil * 10
        delta = harm - softened
        next unless delta.positive?

        move.contributions << contribution(wearer, delta)
        gain = pending.contributions.find { |c| c.seat == attacker && c.amount == harm }
        if gain
          receiver = gain.unit_id ? ledger.unit_by_id(gain.unit_id) : ledger.unit(attacker)
          move.contributions << contribution(receiver, -delta)
        end
      end
    end

    def self.same_unit?(contribution, unit, ledger)
      (contribution.unit_id || ledger.unit(contribution.seat).id) == unit.id
    end

    def self.amount_for(effect, seat, ledger, context, target = nil)
      if effect.formula
        return Formulas.call(effect.formula, seat: seat, ledger: ledger,
                                              self_unit: context.self_unit, target_unit: target || context.target_unit)
      end

      effect.amount.to_i
    end

    # Attacks that hurt a unit with a halving effect do half, rounded up to the
    # nearest 10. Only numeric amounts are affected, and only for attack cards.
    def self.harm(amount, victim, card, ledger)
      return amount unless card.attack?

      factor = ledger.incoming_factor_of(victim)
      return amount if factor == 1.0

      (amount * factor / 10.0).ceil * 10
    end
  end
end
