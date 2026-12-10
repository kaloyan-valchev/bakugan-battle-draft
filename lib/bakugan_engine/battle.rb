module BakuganEngine
  # One battle (one round), 1 unit against 1 unit.
  #
  # Turns: each player gets 2 actions per turn (skipping counts as one).
  # Rules that decide a battle:
  #  - An attack that leaves the attacker NOT behind is a threat. The threatened
  #    player must answer it with a defense that either nullifies the attack or
  #    leaves them strictly ahead. Anything else (a skip, a counter-attack, or a
  #    defense that falls short) loses the battle on the spot.
  #  - An attack that leaves the attacker behind is harmless; no answer is needed.
  #  - Two skips in a row by different players end the battle.
  #  - When neither player can play any more cards, the battle ends.
  #  - Whenever a battle ends without a clear loser, higher G-Power wins.
  class Battle
    Result = Struct.new(:outcome, :winner, :loser, :margin, :reason, keyword_init: true)

    attr_reader :ledger, :supports, :current_seat, :actions_left, :result,
                :attacks_used, :abilities_used

    # units:       { p1: Unit, p2: Unit }
    # hands:       { p1: Hand, p2: Hand }, or plain arrays of cards (wrapped in a
    #              Hand with no reserve). Played cards are refilled from the Hand's
    #              reserve straight away, before the end-of-action checks.
    # first_seat / actions_left: who moves first. By default P2 has 1 action
    # left, because they spent the other one throwing in their Bakugan.
    def initialize(units:, hands:, gate: nil, first_seat: :p2, actions_left: 1, supports: {})
      @supports = supports
      @ledger = Ledger.new(units: units, gate: gate, supports: supports)
      @hands = { p1: as_hand(hands.fetch(:p1)), p2: as_hand(hands.fetch(:p2)) }
      @attacks_used = { p1: 0, p2: 0 }
      @abilities_used = { p1: 0, p2: 0 }
      @played_ids = { p1: [], p2: [] }
      @current_seat = first_seat
      @actions_left = actions_left
      @threat_move = nil
      @result = nil
    end

    # --- looking at the battle ------------------------------------------

    def finished?
      !@result.nil?
    end

    def power(seat)
      @ledger.power(seat)
    end

    def moves
      @ledger.moves
    end

    def hand(seat)
      @hands[seat].cards
    end

    # A seat's cards as plain data, for saving: what is in hand (with its slot),
    # what is still in reserve (in draw order), and what has been played.
    def hand_state(seat)
      { in_hand: @hands[seat].entries.map { |e| [e.card.id, e.slot] },
        reserve: @hands[seat].reserve.map(&:id),
        played: @played_ids[seat].dup }
    end

    # Is `seat` currently facing an attack they must answer?
    def threatened?(seat)
      threat_active? && @threat_move.seat != seat
    end

    def playable?(seat, card)
      return false unless @hands[seat].include?(card)
      return false if support_card?(seat, card) && !@ledger.piece_active?(seat)
      return false if card.attack? && @attacks_used[seat] >= MAX_ATTACKS
      return false if @abilities_used[seat] + card.counts_as > MAX_ABILITIES
      return false if card.fusion? && !@played_ids[seat].include?(card.fusion_of)
      return false if card.conditional? && !Conditions.met?(card.condition_key, self, seat)
      return false unless unlocked_by_gate?(card)

      card.effects.all? do |effect|
        case effect.op
        when :nullify_ability then !default_nullify_target(seat).nil?
        when :nullify_gate then @ledger.gate_state == :open
        else true
        end
      end
    end

    # A card tied to Gate Cards (a higher support-piece level) is playable only
    # while the round's Gate Card is one of them, opened, and not nullified.
    # Checked live, for both players, whoever set the Gate Card.
    def unlocked_by_gate?(card)
      return true if card.unlock_gate_ids.empty?

      gate = @ledger.gate
      !gate.nil? && @ledger.gate_state == :open && card.unlock_gate_ids.include?(gate.id)
    end

    # Can this seat still bring its support piece in? (Once per round.)
    def piece_available?(seat)
      !@supports[seat].nil? && @ledger.piece_move(seat).nil?
    end

    def playable_cards(seat)
      @hands[seat].cards.select { |card| playable?(seat, card) }
    end

    # --- taking actions --------------------------------------------------

    def skip(seat)
      begin_action(seat)
      threatened = threatened?(seat)
      lead = lead_over(seat)
      previous = moves.last

      record(Move.new(number: @ledger.next_number, seat: seat, type: :skip))
      return finish_loss(seat, lead, :failed_response) if threatened

      if previous && previous.type == :skip && previous.seat != seat
        return finish_by_comparison(:skip_skip)
      end

      wrap_up_action
    end

    # Bring in the support piece: 1 action, no card, no cap used. Its power merges
    # first, then its built-in effects apply, and only then are the totals compared,
    # so it can answer a threat just like a defense.
    def bring_in(seat)
      begin_action(seat)
      raise IllegalMove, "there is no support piece to bring in" unless @supports[seat]
      raise IllegalMove, "the support piece was already brought in" unless piece_available?(seat)

      threatened = threatened?(seat)
      move = record(Move.new(number: @ledger.next_number, seat: seat, type: :bring_in))
      EffectResolver.apply(move, @supports[seat], seat, @ledger)
      EffectResolver.soften_pending_attack(move, @supports[seat], seat, @threat_move, @ledger) if threatened
      @hands[seat].add_extras(@supports[seat].cards)
      after_effect_action(seat, move, threatened)
    end

    def open_gate(seat)
      begin_action(seat)
      raise IllegalMove, "there is no Gate Card" unless @ledger.gate
      raise IllegalMove, "the Gate Card can't be opened now" unless @ledger.gate_state == :closed

      threatened = threatened?(seat)
      move = record(Move.new(number: @ledger.next_number, seat: seat, type: :open_gate))
      after_effect_action(seat, move, threatened)
    end

    # target_move: which opponent ability a nullify aims at (default: their latest)
    # warp_to:     for Time Warp, the move number to rewind to
    def play_ability(seat, card, target_move: nil, warp_to: nil)
      begin_action(seat)
      card = find_in_hand(seat, card)
      raise IllegalMove, "#{card.name} can't be played right now" unless playable?(seat, card)

      voids, ability_target = voids_for(seat, card, target_move)
      warp = warp_for(card, warp_to)
      threatened = threatened?(seat)
      lead = lead_over(seat)

      consume(seat, card)

      if threatened && !card.defends?
        # A pure attack can't answer a threat. It is recorded, but never resolves.
        record(Move.new(number: @ledger.next_number, seat: seat, type: :ability, card: card))
        return finish_loss(seat, lead, :failed_response)
      end

      move = record(Move.new(number: @ledger.next_number, seat: seat, type: :ability,
                             card: card, voids: voids, warp_to: warp,
                             target_move: ability_target))
      EffectResolver.apply(move, card, seat, @ledger)
      after_effect_action(seat, move, threatened)
    end

    # --- helpers for the computer player and the UI -----------------------

    def options(seat)
      list = [{ kind: :skip }]
      list << { kind: :open_gate } if @ledger.gate && @ledger.gate_state == :closed
      list << { kind: :bring_in } if piece_available?(seat)

      playable_cards(seat).each do |card|
        if card.effects.any? { |e| e.op == :time_warp }
          (0...@ledger.next_number).each { |point| list << { kind: :ability, card: card, warp_to: point } }
        else
          list << { kind: :ability, card: card }
        end
      end
      list
    end

    def perform(seat, option)
      case option[:kind]
      when :skip then skip(seat)
      when :open_gate then open_gate(seat)
      when :bring_in then bring_in(seat)
      when :ability
        play_ability(seat, option[:card], target_move: option[:target_move], warp_to: option[:warp_to])
      else raise ArgumentError, "unknown option: #{option[:kind]}"
      end
    end

    def deep_copy
      Marshal.load(Marshal.dump(self))
    end

    # A copy for `seat` to think with: the other player's hand is replaced by one
    # unknown card, so nothing hidden can leak into the computer's decisions. The
    # unknown card keeps the opponent "able to play" until they hit the public
    # 6-ability cap, which is all a human could tell from the table.
    def masked_for(seat)
      copy = deep_copy
      copy.mask_hand!(BakuganEngine.opponent_of(seat))
      copy
    end

    # The moves as plain data: enough to rebuild this battle later with #replay.
    def log_entries
      moves.map do |m|
        { seat: m.seat, kind: m.type, card_id: m.card&.id,
          target_move: m.target_move, warp_to: m.warp_to }
      end
    end

    # Replays recorded moves on a freshly built battle, e.g. when a round is
    # loaded from the database.
    def replay(entries)
      entries.each do |entry|
        seat = entry[:seat].to_sym
        case entry[:kind].to_sym
        when :skip then skip(seat)
        when :open_gate then open_gate(seat)
        when :bring_in then bring_in(seat)
        when :ability
          play_ability(seat, entry[:card_id], target_move: entry[:target_move], warp_to: entry[:warp_to])
        else raise ArgumentError, "unknown move kind: #{entry[:kind]}"
        end
      end
      self
    end

    protected

    def mask_hand!(seat)
      unknown = Card.new(id: -1, name: "unknown card", categories: [:spell])
      @hands[seat] = Hand.new(entries: [Hand::Entry.new(unknown, :spell)], reserve: [])
    end

    private

    def as_hand(cards_or_hand)
      return cards_or_hand if cards_or_hand.is_a?(Hand)

      entries = cards_or_hand.map { |card| Hand::Entry.new(card, card.primary) }
      Hand.new(entries: entries, reserve: [])
    end

    def begin_action(seat)
      raise IllegalMove, "the battle is over" if finished?
      raise IllegalMove, "it is not #{seat}'s turn" unless seat == @current_seat
    end

    def record(move)
      @ledger.append(move)
    end

    def lead_over(seat)
      power(BakuganEngine.opponent_of(seat)) - power(seat)
    end

    def find_in_hand(seat, card_or_id)
      id = card_or_id.respond_to?(:id) ? card_or_id.id : card_or_id
      @hands[seat].cards.find { |c| c.id == id } || raise(IllegalMove, "that card is not in #{seat}'s hand")
    end

    # Using a card spends it, whatever happens to its effects later. Counters
    # only ever go up: a nullified or time-warped card still counts.
    def consume(seat, card)
      @hands[seat].play(card)
      @abilities_used[seat] += card.counts_as
      @attacks_used[seat] += 1 if card.attack?
      @played_ids[seat] << card.id
    end

    def support_card?(seat, card)
      piece = @supports[seat]
      !piece.nil? && piece.cards.any? { |c| c.id == card.id }
    end

    def default_nullify_target(seat)
      @ledger.latest_active(seat: BakuganEngine.opponent_of(seat), type: :ability)
    end

    def voids_for(seat, card, target_move)
      opponent = BakuganEngine.opponent_of(seat)
      voids = []
      ability_target = nil

      card.effects.each do |effect|
        case effect.op
        when :nullify_ability
          target = target_move ? @ledger.find(target_move) : default_nullify_target(seat)
          valid = target && target.type == :ability && target.seat == opponent && @ledger.active?(target)
          raise IllegalMove, "there is no ability to nullify" unless valid

          voids << target.number
          ability_target ||= target.number
        when :nullify_gate
          raise IllegalMove, "the Gate Card is not open" unless @ledger.gate_state == :open

          opening = @ledger.moves.reverse.find { |m| m.type == :open_gate && @ledger.active?(m) }
          voids << opening.number
        end
      end
      [voids, ability_target]
    end

    def warp_for(card, warp_to)
      return nil unless card.effects.any? { |e| e.op == :time_warp }

      valid = warp_to.is_a?(Integer) && warp_to >= 0 && warp_to < @ledger.next_number
      raise IllegalMove, "Time Warp needs a point earlier in the log" unless valid

      warp_to
    end

    # --- threats ---------------------------------------------------------

    def threat_active?
      return false unless @threat_move
      return false unless @ledger.active?(@threat_move)

      attacker = @threat_move.seat
      power(attacker) >= power(BakuganEngine.opponent_of(attacker))
    end

    # After a move that has effects (an ability or opening the Gate Card).
    def after_effect_action(seat, move, threatened)
      opponent = BakuganEngine.opponent_of(seat)

      if threatened
        return finish_loss(seat, power(opponent) - power(seat), :failed_response) if threat_active?

        @threat_move = nil
      end

      if move.type == :ability && move.card.attack? && @ledger.active?(move) &&
         power(seat) >= power(opponent)
        @threat_move = move
      end
      @threat_move = nil unless threat_active?

      wrap_up_action
    end

    def wrap_up_action
      # Opening the Gate Card is an action too, so a closed Gate Card keeps the battle alive.
      gate_openable = @ledger.gate && @ledger.gate_state == :closed
      piece_left = SEATS.any? { |s| piece_available?(s) }
      if !gate_openable && !piece_left && SEATS.none? { |s| playable_cards(s).any? }
        return finish_by_comparison(:caps_exhausted)
      end

      @actions_left -= 1
      if @actions_left <= 0
        @current_seat = BakuganEngine.opponent_of(@current_seat)
        @actions_left = ACTIONS_PER_TURN
      end
      self
    end

    # --- ending the battle -----------------------------------------------

    def finish_loss(loser, margin, reason)
      @result =
        if margin <= 0
          Result.new(outcome: :tie, winner: nil, loser: nil, margin: 0, reason: reason)
        else
          Result.new(outcome: :win, winner: BakuganEngine.opponent_of(loser),
                     loser: loser, margin: margin, reason: reason)
        end
      self
    end

    def finish_by_comparison(reason)
      difference = power(:p1) - power(:p2)
      @result =
        if difference.zero?
          Result.new(outcome: :tie, winner: nil, loser: nil, margin: 0, reason: reason)
        else
          winner = difference > 0 ? :p1 : :p2
          Result.new(outcome: :win, winner: winner, loser: BakuganEngine.opponent_of(winner),
                     margin: difference.abs, reason: reason)
        end
      self
    end
  end
end
