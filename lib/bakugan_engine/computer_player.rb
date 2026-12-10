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
  # peek at hidden cards. It also looks one reply ahead for the one answer the
  # opponent can always make, a skip, because "skip, skip" ends the battle.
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

    # [bucket, margin]: lower is better.
    def rank(view, seat, option, already_lost)
      copy = view.deep_copy
      copy.perform(seat, option)
      result = copy.result || skip_reply_result(copy, seat)
      if result.nil?
        # The round goes on, but a unit may have been defeated by this very move.
        newly_lost = losses(copy, seat) - already_lost
        return newly_lost.positive? ? [LOSS, newly_lost] : [NOT_LOSING, 0]
      end
      return [NOT_LOSING, 0] if result.winner == seat
      return [TIE, 0] if result.outcome == :tie

      [LOSS, result.margin]
    rescue IllegalMove
      [LOSS, Float::INFINITY]
    end

    # Life Gauge points `seat` has lost in this round so far.
    def losses(battle, seat)
      battle.outcomes.select { |o| o.loser == seat }.sum(&:margin)
    end

    # If the turn passes to the opponent, what happens if they simply skip?
    # Only counts when that skip beats us; otherwise the battle just goes on.
    def skip_reply_result(copy, seat)
      opponent = BakuganEngine.opponent_of(seat)
      return nil unless copy.current_seat == opponent

      reply = copy.deep_copy
      reply.skip(opponent)
      reply.finished? && reply.result.loser == seat ? reply.result : nil
    end
  end
end
