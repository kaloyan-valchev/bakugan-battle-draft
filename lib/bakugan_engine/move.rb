module BakuganEngine
  # One entry in the battle log. Moves are never deleted or edited: a move that
  # gets nullified or time-warped away is marked as voided and stays visible.
  class Move
    # unit_id nil means the seat's main unit.
    # a change to one unit's G-Power. `link` is shared by the two halves of a transfer (nil otherwise)
    Contribution = Struct.new(:seat, :amount, :unit_id, :link)
    Modifier = Struct.new(:seat, :factor, :unit_id)       # e.g. "halve incoming attacks"

    # A block laid by this move: `seat` may not do the things in `what`, for `lasts` of
    # its own actions after this move (or "round"), while `condition` holds (if given).
    Block = Struct.new(:seat, :what, :lasts, :condition)

    attr_reader :number, :seat, :type, :card, :voids, :warp_to, :target_move,
                :contributions, :modifiers, :unit_id, :target_unit_id, :for_unit_id,
                :blocks, :detaches
    attr_accessor :voided_by

    # type: :ability, :skip, :open_gate, :bring_in (a support piece), :throw (a Trap or
    # second Bakugan joins) or :combine (units pool their power)
    # unit_id: the unit whose card was played; target_unit_id: the opposing unit it was
    # aimed at; for_unit_id: the own unit it was played for (e.g. the unit under threat)
    # voids: numbers of earlier moves this move nullifies
    # warp_to: for Time Warp, the move number to rewind to
    # target_move: the ability move a nullify was aimed at
    def initialize(number:, seat:, type:, card: nil, voids: [], warp_to: nil, target_move: nil,
                   unit_id: nil, target_unit_id: nil, for_unit_id: nil)
      @number = number
      @seat = seat
      @type = type
      @card = card
      @voids = voids
      @warp_to = warp_to
      @target_move = target_move
      @unit_id = unit_id
      @target_unit_id = target_unit_id
      @for_unit_id = for_unit_id
      @contributions = []
      @modifiers = []
      @blocks = []
      @detaches = []   # seats whose support piece this move detached
      @voided_by = nil
    end

    # Moves whose effects Time Warp can undo.
    def effect_move?
      type == :ability || type == :open_gate || type == :bring_in
    end

    def time_warp?
      !warp_to.nil?
    end
  end
end
