module BakuganEngine
  # What a finished battle does to the game: Life Gauges, capture, game over.
  module Resolution
    Settlement = Struct.new(:gauges, :captured_seats, :captured_unit_ids,
                            :game_over, :game_result, :winner, keyword_init: true)

    # results: things that respond to `loser` (a seat or nil) and `margin`.
    # One entry for a 1v1 battle, or one per matched pair in a multi-unit round.
    # gauges:  { p1: 500, p2: 500 }
    # capture: false turns capturing off; a big margin then only costs Life Gauge.
    def self.settle(results, gauges, capture: true)
      gauges = gauges.dup
      captured_seats = []
      captured_unit_ids = []

      results.each do |r|
        next if r.loser.nil? || r.margin <= 0

        gauges[r.loser] = [gauges[r.loser] - r.margin, 0].max
        next unless capture && r.margin >= CAPTURE_MARGIN

        captured_seats << r.loser
        captured_unit_ids.concat(Array(r.loser_unit)) if r.respond_to?(:loser_unit) && r.loser_unit
      end

      losers = SEATS.select { |seat| gauges[seat] <= 0 } | captured_seats

      result =
        if losers.length == 2 then :draw
        elsif losers.length == 1 then :win
        end
      winner = losers.length == 1 ? BakuganEngine.opponent_of(losers.first) : nil

      Settlement.new(gauges: gauges, captured_seats: captured_seats.uniq,
                     captured_unit_ids: captured_unit_ids, game_over: !losers.empty?,
                     game_result: result, winner: winner)
    end
  end
end
