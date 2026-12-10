module BakuganEngine
  # The append-only log of a battle, plus everything derived from it:
  # which moves still count, and each unit's current G-Power.
  #
  # Nothing is ever undone. A nullify or Time Warp marks earlier moves as
  # voided, and the powers are simply recalculated from the moves that still count.
  #
  # A seat has one main unit, and may later throw in one more unit (a Trap or a
  # second Bakugan). Most questions can be asked per seat (meaning the main unit)
  # or per unit id.
  class Ledger
    attr_reader :moves, :gate

    # units:    { seat => Unit } (the main unit; an array's first element is the main)
    # add_ons:  { seat => Unit } units that join the field once a :throw move is logged
    # supports: { seat => SupportPiece } attached to the seat's main unit
    def initialize(units:, gate: nil, supports: {}, add_ons: {})
      @units = units.transform_values { |u| Array(u).first }
      @add_ons = add_ons
      @supports = supports
      @gate = gate
      @moves = []
    end

    # --- units -----------------------------------------------------------

    # The seat's main unit.
    def unit(seat)
      @units.fetch(seat)
    end

    # Every unit that is on the field for this seat right now (a thrown-in add-on included).
    def field_units(seat)
      list = [unit(seat)]
      list << @add_ons[seat] if @add_ons[seat] && throw_move(seat)
      list
    end

    def unit_by_id(id)
      (@units.values + @add_ons.values).find { |u| u.id == id }
    end

    def main_unit?(unit)
      @units[unit.seat] == unit
    end

    # --- the log ---------------------------------------------------------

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

    # For a player's private view: swap a closed Gate Card they didn't set for a blank one.
    def hide_gate!
      @gate = GateCard.new(id: -1, name: "face-down Gate Card", setter: @gate.setter)
    end

    # :closed (not opened, or its opening was rewound), :open, or :nullified
    def gate_state
      opening = @moves.reverse.find { |m| m.type == :open_gate }
      return :closed unless opening
      return :open if active?(opening)

      voider = find(opening.voided_by)
      voider.time_warp? ? :closed : :nullified
    end

    def gate_bonus_of(unit)
      return 0 unless @gate && gate_state == :open
      return 0 unless @gate.element && @gate.element == unit.element

      @gate.bonus
    end

    def gate_bonus(seat)
      gate_bonus_of(unit(seat))
    end

    # --- support pieces and thrown-in units ---------------------------------

    # The bring-in move of a seat's support piece, if it has been brought in (even if voided).
    def piece_move(seat)
      @moves.find { |m| m.type == :bring_in && m.seat == seat }
    end

    # Is the piece in play right now? A Time Warp or nullify can send it away again.
    def piece_active?(seat)
      move = piece_move(seat)
      !move.nil? && active?(move) && !detached?(seat)
    end

    # Has an effect that still counts torn the seat's support piece off? (Voiding the
    # detaching move puts the piece back.)
    def detached?(seat)
      @moves.any? { |m| active?(m) && m.detaches.include?(seat) }
    end

    # Does this move's G-Power still count? A voided move never does, and neither does
    # the bring-in of a piece that has since been detached.
    def counts?(move)
      active?(move) && !(move.type == :bring_in && detached?(move.seat))
    end

    # The move that threw the seat's add-on unit in (Time Warp does not undo throws).
    def throw_move(seat)
      @moves.find { |m| m.type == :throw && m.seat == seat }
    end

    # --- G-Power ---------------------------------------------------------

    # Printed G-Power plus the merged piece (on the main unit). Gate bonuses and
    # temporary effects are not part of it.
    def base_level_of(unit)
      merged = main_unit?(unit) && piece_active?(unit.seat) ? @supports.fetch(unit.seat).power : 0
      unit.base_level + merged
    end

    def base_level(seat)
      base_level_of(unit(seat))
    end

    # Current G-Power of one unit: base level + Gate bonus + every effect that still counts.
    def power_of(unit)
      total = base_level_of(unit) + gate_bonus_of(unit)
      @moves.each do |m|
        next unless counts?(m)

        m.contributions.each { |c| total += c.amount if contribution_unit(c) == unit }
      end
      [total, 0].max
    end

    # The seat's main unit's power. (Most 1v1 questions are asked this way.)
    def power(seat)
      power_of(unit(seat))
    end

    # Product of all active "halve incoming attacks" effects on a unit.
    def incoming_factor_of(unit)
      factor = unit.incoming_attack_factor
      @moves.each do |m|
        next unless counts?(m)

        m.modifiers.each { |mod| factor *= mod.factor if modifier_unit(mod) == unit }
      end
      factor
    end

    def incoming_factor(seat)
      incoming_factor_of(unit(seat))
    end

    def latest_active(seat:, type:)
      @moves.reverse.find { |m| m.seat == seat && m.type == type && active?(m) }
    end

    private

    def contribution_unit(contribution)
      contribution.unit_id ? unit_by_id(contribution.unit_id) : unit(contribution.seat)
    end

    def modifier_unit(modifier)
      modifier.unit_id ? unit_by_id(modifier.unit_id) : unit(modifier.seat)
    end
  end
end
