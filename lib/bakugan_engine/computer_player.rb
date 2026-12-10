module BakuganEngine
  # A computer opponent that plays not to lose. It looks at every move it could
  # make, tries each one on a copy of the battle, throws away the ones that lose
  # the round immediately, and picks randomly among what is left. It only ever
  # sees what a human in its seat would see (public powers and its own hand).
  class ComputerPlayer
    def initialize(rng: Random.new)
      @rng = rng
    end

    def choose(battle, seat)
      options = battle.options(seat)
      safe = options.reject { |option| loses?(battle, seat, option) }
      pool = safe.empty? ? options : safe
      pool.sample(random: @rng)
    end

    private

    def loses?(battle, seat, option)
      copy = battle.deep_copy
      copy.perform(seat, option)
      copy.finished? && copy.result.loser == seat
    rescue IllegalMove
      true
    end
  end
end
