module BakuganEngine
  # One entry in the battle log. Moves are never deleted or edited: a move that
  # gets nullified or time-warped away is marked as voided and stays visible.
  class Move
    Contribution = Struct.new(:seat, :amount)   # a change to one unit's G-Power
    Modifier = Struct.new(:seat, :factor)       # e.g. "halve incoming attacks"

    attr_reader :number, :seat, :type, :card, :voids, :warp_to, :target_move,
                :contributions, :modifiers
    attr_accessor :voided_by

    # type: :ability, :skip, :open_gate or :bring_in (a support piece)
    # voids: numbers of earlier moves this move nullifies
    # warp_to: for Time Warp, the move number to rewind to
    # target_move: the ability move a nullify was aimed at
    def initialize(number:, seat:, type:, card: nil, voids: [], warp_to: nil, target_move: nil)
      @number = number
      @seat = seat
      @type = type
      @card = card
      @voids = voids
      @warp_to = warp_to
      @target_move = target_move
      @contributions = []
      @modifiers = []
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
