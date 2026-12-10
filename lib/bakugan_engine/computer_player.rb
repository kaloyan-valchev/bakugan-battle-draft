module BakuganEngine
  # A computer opponent that plays not to lose. For every move it could make, it
  # tries the move on a copy of the battle and files the outcome in order of
  # preference:
  #
  #   1. not losing (a win, or a battle that goes on) - picked at random, so play varies
  #   2. a tie
  #   3. a loss, the smaller the margin the better (this also avoids the
  #      500-point margins that capture a Bakugan)
  #
  # It sees only what a human in its seat would see: the opponent's hand is
  # replaced by a "mystery card" in every copy (Battle#masked_for), so it can't
  # peek at hidden cards. When its move passes the turn, it also looks at every reply
  # the opponent could make that it can see (a skip, opening the Gate Card, bringing in a
  # piece, a throw-in, or combining) and assumes the worst one.
  #
  # Among moves that don't lose, it prefers the ones that leave its units further ahead
  # in total G-Power (to the nearest 100, so its play still varies).
  class ComputerPlayer
    NOT_LOSING = 0
    TIE = 1
    LOSS = 2

    def initialize(rng: Random.new)
      @rng = rng
    end

    def choose(battle, seat)
      view = battle.masked_for(seat)
      already_lost = losses(view, seat)
      ranked = battle.options(seat).map { |option| [option, rank(view, seat, option, already_lost)] }
      best = ranked.map(&:last).min
      ranked.select { |_, rank| rank == best }.map(&:first).sample(random: @rng)
    end

    private

    # [bucket, margin, deficit]: lower is better.
    def rank(view, seat, option, already_lost)
      copy = view.deep_copy
      copy.perform(seat, option)
      worst_of(evaluate(copy, seat, already_lost), replies(copy, seat, already_lost))
    rescue IllegalMove
      [LOSS, Float::INFINITY, 0]
    end

    # How a battle state looks for `seat`.
    def evaluate(battle, seat, already_lost)
      result = battle.result
      if result.nil?
        # The round goes on, but a unit may have been defeated by this very move.
        newly_lost = losses(battle, seat) - already_lost
        return [LOSS, newly_lost, 0] if newly_lost.positive?

        return [NOT_LOSING, 0, -(advantage(battle, seat) / 100.0).round]
      end
      return [NOT_LOSING, 0, 0] if result.winner == seat
      return [TIE, 0, 0] if result.outcome == :tie

      [LOSS, result.margin, 0]
    end

    # The worst thing the opponent can do next, if the turn is theirs.
    def replies(battle, seat, already_lost)
      opponent = BakuganEngine.opponent_of(seat)
      return [] if battle.finished? || battle.current_seat != opponent

      # The mystery card stands for a hidden hand, so what it does is unknown: leave it out.
      battle.options(opponent).reject { |reply| reply[:card]&.id == -1 }.filter_map do |reply|
        after = battle.deep_copy
        after.perform(opponent, reply)
        evaluate(after, seat, already_lost)
      rescue IllegalMove
        nil
      end
    end

    def worst_of(own, replies)
      ([own] + replies).max_by { |rank| [rank[0], rank[1], rank[2]] }
    end

    # Total G-Power of the units still fighting, ours minus theirs.
    def advantage(battle, seat)
      total = ->(who) { battle.units_in_fight(who).sum { |unit| battle.power_of(unit) } }
      total.call(seat) - total.call(BakuganEngine.opponent_of(seat))
    end

    # Life Gauge points `seat` has lost in this round so far.
    def losses(battle, seat)
      battle.outcomes.select { |o| o.loser == seat }.sum(&:margin)
    end
  end
end
