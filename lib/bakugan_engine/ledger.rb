module BakuganEngine
  # The append-only log of a battle, plus everything derived from it:
  # which moves still count, and each unit's current G-Power.
  #
  # Nothing is ever undone. A nullify or Time Warp marks earlier moves as
  # voided, and the powers are simply recalculated from the moves that still count.
  class Ledger
    attr_reader :moves, :gate

    def initialize(units:, gate: nil)
      @units = units
      @gate = gate
      @moves = []
    end

    def unit(seat)
      @units.fetch(seat)
    end

    def next_number
      @moves.length + 1
    end

    def append(move)
      @moves << move
      recompute_voids
      move
    end

    def find(number)
      @moves.find { |m| m.number == number }
    end

    def active?(move)
      move.voided_by.nil?
    end

    # Work out which moves are voided. We go from the newest move to the oldest.
    # A voiding move can only point at older moves, and whether it is itself
    # voided is decided by even newer moves, which we have already handled. That
    # makes "nullify the nullifier" chains come out right with no special cases.
    def recompute_voids
      @moves.each { |m| m.voided_by = nil }

      @moves.reverse_each do |m|
        next unless m.voided_by.nil?

        m.voids.each do |number|
          target = find(number)
          target.voided_by ||= m.number if target
        end

        next unless m.time_warp?

        @moves.each do |other|
          next unless other.effect_move?
          next unless other.number > m.warp_to && other.number < m.number

          other.voided_by ||= m.number
        end
      end
    end

    # :closed (not opened, or its opening was rewound), :open, or :nullified
    def gate_state
      opening = @moves.reverse.find { |m| m.type == :open_gate }
      return :closed unless opening
      return :open if active?(opening)

      voider = find(opening.voided_by)
      voider.time_warp? ? :closed : :nullified
    end

    def gate_bonus(seat)
      return 0 unless @gate && gate_state == :open
      return 0 unless @gate.element && @gate.element == unit(seat).element

      @gate.bonus
    end

    # Current G-Power: base level + Gate bonus + every effect that still counts.
    def power(seat)
      total = unit(seat).base_level + gate_bonus(seat)
      @moves.each do |m|
        next unless active?(m)

        m.contributions.each { |c| total += c.amount if c.seat == seat }
      end
      [total, 0].max
    end

    # Product of all active "halve incoming attacks" effects on a unit.
    def incoming_factor(seat)
      factor = unit(seat).incoming_attack_factor
      @moves.each do |m|
        next unless active?(m)

        m.modifiers.each { |mod| factor *= mod.factor if mod.seat == seat }
      end
      factor
    end

    def latest_active(seat:, type:)
      @moves.reverse.find { |m| m.seat == seat && m.type == type && active?(m) }
    end
  end
end
