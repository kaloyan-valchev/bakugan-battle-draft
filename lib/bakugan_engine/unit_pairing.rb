module BakuganEngine
  # When a round ends on skip-skip or when the caps run out and a side has
  # several units, units are matched highest against highest, second against
  # second, and each pair is settled on its own.
  module UnitPairing
    Pair = Struct.new(:winner, :loser, :margin, :loser_unit, keyword_init: true)

    # (units is for the caller; the pairing only needs ids and power)
    # sides: { p1: [{ id:, power: }, ...], p2: [...] }
    # A unit with no partner on the other side is unopposed: it neither wins nor loses.
    def self.match(sides)
      sorted = SEATS.to_h { |seat| [seat, sides.fetch(seat).sort_by { |u| -u[:power] }] }
      count = sorted.values.map(&:length).min

      Array.new(count) do |i|
        a = sorted[:p1][i]
        b = sorted[:p2][i]

        if a[:power] == b[:power]
          Pair.new(winner: nil, loser: nil, margin: 0, loser_unit: nil)
        elsif a[:power] > b[:power]
          Pair.new(winner: :p1, loser: :p2, margin: a[:power] - b[:power], loser_unit: b[:id])
        else
          Pair.new(winner: :p2, loser: :p1, margin: b[:power] - a[:power], loser_unit: a[:id])
        end
      end
    end
  end
end
