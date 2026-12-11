module BakuganEngine
  # One battle (one round). Each side has a main unit and may throw in one more
  # (a Trap or second Bakugan), or bring in a support piece.
  #
  # Turns: each player gets 2 actions per turn (skipping counts as one).
  # Rules that decide a battle:
  #  - An attack that leaves the attacking unit strictly AHEAD of its target is a
  #    threat to that target. The threatened player must answer it with a move that
  #    nullifies the attack or brings the target level with (or above) the attacker. Anything else (a
  #    skip, a counter-attack, a defense that falls short) defeats the threatened
  #    unit on the spot. With several threats, each answer deals with one.
  #  - An attack that leaves the attacker level or behind is harmless; no answer is needed.
  #  - A defeated unit leaves the round with its cards. Its margin is charged to its
  #    owner's Life Gauge. The round ends when a side has no unit left.
  #  - Combined units fight as one pooled total, and are defeated together.
  #  - Two skips in a row by different players end the battle.
  #  - When neither player can do anything but skip, the battle ends.
  #  - When a battle ends without a clear loser, units are matched highest against
  #    highest and the higher G-Power wins each pair.
  class Battle
    # Lets a single Gate Card effect go through the same resolver as a card's effects.
    GateEffectSource = Struct.new(:effects) do
      def attack?
        false
      end
    end

    Result = Struct.new(:outcome, :winner, :loser, :margin, :reason, keyword_init: true)

    # One unit (or combined group) losing: who loses, by how much, and which units go.
    Outcome = Struct.new(:loser, :margin, :loser_unit, :reason, keyword_init: true)

    # An attack that is waiting for an answer: attacker unit against target unit.
    # answered_by: the move that dealt with the threat. If that move is later voided
    # (nullified or time-warped), the threat is back whenever the attacker is still ahead.
    Threat = Struct.new(:move, :attacker, :target, :answered_by)

    attr_reader :ledger, :supports, :current_seat, :actions_left, :result,
                :attacks_used, :abilities_used

    # units:       { p1: Unit, p2: Unit } the main units
    # hands:       { p1: Hand, p2: Hand }, or plain arrays of cards (wrapped in a
    #              Hand with no reserve). Played cards are refilled from the Hand's
    #              reserve straight away, before the end-of-action checks.
    # supports:    { seat => SupportPiece } brought in later with #bring_in
    # add_ons:     { seat => AddOn } a Trap or second Bakugan, thrown in later with #throw_in
    # first_seat / actions_left: who moves first. By default P2 has 1 action
    # left, because they spent the other one throwing in their Bakugan.
    def initialize(units:, hands:, gate: nil, first_seat: :p2, actions_left: 1, supports: {}, add_ons: {})
      @supports = supports
      @add_ons = add_ons
      mains = units.transform_values { |u| Array(u).first }
      @ledger = Ledger.new(units: mains, gate: gate, supports: supports,
                           add_ons: add_ons.transform_values(&:unit))
      @hands = {}
      SEATS.each { |seat| @hands[mains.fetch(seat).id] = as_hand(hands.fetch(seat)) }
      add_ons.each_value { |add_on| @hands[add_on.unit.id] = as_hand(add_on.hand) }

      @attacks_used = { p1: 0, p2: 0 }
      @abilities_used = { p1: 0, p2: 0 }
      @played_ids = {}
      @current_seat = first_seat
      @actions_left = actions_left
      @threats = []
      @defeated = []
      @revived = {}   # unit id => number of the revive move that brought it back
      @combined = {}
      @outcomes = []
      @result = nil
    end

    # --- looking at the battle ------------------------------------------

    def finished?
      !@result.nil?
    end

    # The main unit's power (all a 1v1 round needs).
    def power(seat)
      @ledger.power(seat)
    end

    def power_of(unit)
      @ledger.power_of(unit)
    end

    def moves
      @ledger.moves
    end

    # Units of a seat that are on the field and not defeated, main first.
    def units_in_fight(seat)
      @ledger.field_units(seat).reject { |unit| defeated?(unit) }
    end

    # Defeated, unless a revive that still counts has brought it back.
    def defeated?(unit)
      @defeated.include?(unit.id) && !revived_now?(unit.id)
    end

    def defeated_unit_ids
      @defeated.select { |id| !revived_now?(id) }
    end

    def revived_now?(unit_id)
      number = @revived[unit_id]
      !number.nil? && @ledger.active?(@ledger.find(number))
    end

    # Every defeat of the round that still stands (a unit that was revived is not a loss).
    def outcomes
      @outcomes.reject { |o| o.loser_unit.all? { |id| revived_now?(id) } }
    end

    # Which units are pooled into one, as a list of unit ids per seat.
    def combined_unit_ids(seat)
      @combined[seat]
    end

    # The cards a seat can reach right now: every unit still in the fight.
    def hand(seat)
      units_in_fight(seat).flat_map { |unit| cards_in(unit) }
    end

    # The cards in a unit's hand. A card put back by a revive that was later voided is gone again.
    def cards_in(unit)
      @hands[unit.id].entries.select { |e| e.via.nil? || @ledger.active?(@ledger.find(e.via)) }.map(&:card)
    end

    # One unit's cards as plain data, for saving: what is in hand (with its slot),
    # what is still in reserve (in draw order), and what has been played.
    def unit_hand_state(unit)
      hand = @hands[unit.id]
      live = hand.entries.select { |e| cards_in(unit).include?(e.card) }
      { in_hand: live.map { |e| [e.card.id, e.slot] },
        reserve: hand.reserve.map(&:id),
        played: played_ids(unit) - live.map { |e| e.card.id } }
    end

    # The main unit's cards as plain data.
    def hand_state(seat)
      unit_hand_state(@ledger.unit(seat))
    end

    # Is `seat` currently facing an attack it must answer?
    def threatened?(seat)
      pending_against(seat).any?
    end

    # The units of `seat` that currently face an unanswered attack.
    def threatened_units(seat)
      pending_against(seat).map(&:target).uniq
    end

    def playable?(seat, card, blocks: true)
      owner = hand_owner(seat, card)
      return false unless owner
      return false if blocks && card_blocked?(seat, card)
      return false if support_card?(seat, card) && !@ledger.piece_active?(seat)
      return false if card.attack? && @attacks_used[seat] >= MAX_ATTACKS
      return false if @abilities_used[seat] + card.counts_as > MAX_ABILITIES
      return false if card.fusion? && !played_ids(owner).include?(card.fusion_of)
      return false if card.conditional? && !Conditions.met?(card.condition_key, self, seat)
      return false unless unlocked_by_gate?(card)

      card.effects.all? do |effect|
        case effect.op
        when :nullify_ability then !default_nullify_target(seat).nil?
        when :nullify_gate then @ledger.gate_state == :open
        when :revive then !revive_target(seat, effect).nil?
        when :detach then @ledger.piece_active?(effect.side == :self ? seat : BakuganEngine.opponent_of(seat))
        when :multiply then multiplies_something?(seat, effect)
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

    # Only the player who set the Gate Card may open it (a Gate Card with no recorded setter,
    # as in plain tests, can be opened by either player).
    def can_open_gate?(seat)
      gate = @ledger.gate
      !gate.nil? && (gate.setter.nil? || gate.setter == seat)
    end

    def gate_openable_by?(seat)
      can_open_gate?(seat) && @ledger.gate_state == :closed
    end

    # Can this seat still bring its support piece in? (Once per round.)
    def piece_available?(seat)
      !@supports[seat].nil? && @ledger.piece_move(seat).nil?
    end

    # Can this seat still throw in its Trap or second Bakugan? (Once per round.)
    def add_on_available?(seat)
      !@add_ons[seat].nil? && @ledger.throw_move(seat).nil?
    end

    # Combining pools two units' power. Needs two units in the fight, not yet combined.
    def can_combine?(seat)
      units_in_fight(seat).length >= 2 && !@combined.key?(seat)
    end

    def playable_cards(seat, blocks: true)
      hand(seat).select { |card| playable?(seat, card, blocks: blocks) }
    end

    # --- blocks ---------------------------------------------------------------

    # The blocks that currently bite on `seat`: [{ what:, actions_left:, by: move number }].
    # actions_left is nil for a block that lasts the whole round.
    def active_blocks(seat)
      found = []
      @ledger.moves.each do |move|
        next unless @ledger.active?(move)

        move.blocks.each do |block|
          next unless block.seat == seat
          next if block.condition && !Conditions.met?(block.condition, self, seat)

          taken = @ledger.moves.count { |m| m.seat == seat && m.number > move.number }
          left = block.lasts == "round" ? nil : block.lasts - taken
          next if left && left <= 0

          found << { what: block.what, actions_left: left, by: move.number }
        end
      end
      found
    end

    # Is the seat stopped from taking this kind of action ("gate", "bring_in", "throw", "combine")?
    def action_blocked?(seat, kind)
      active_blocks(seat).any? { |b| b[:what].include?(kind.to_s) }
    end

    def card_blocked?(seat, card)
      kinds = ["abilities"]
      kinds << "attacks" if card.attack?
      kinds << "defenses" if card.categories.include?(:defense)
      kinds << "spells" if card.spell?
      active_blocks(seat).any? { |b| (b[:what] & kinds).any? }
    end

    # --- taking actions --------------------------------------------------

    def skip(seat)
      begin_action(seat)
      threats = pending_against(seat)
      previous = moves.last

      record(Move.new(number: @ledger.next_number, seat: seat, type: :skip))
      return answer_failed(seat, threats, :failed_response) if threats.any?

      if previous && previous.type == :skip && previous.seat != seat
        return finish_by_pairing(:skip_skip)
      end

      wrap_up_action
    end

    def open_gate(seat)
      begin_action(seat)
      raise IllegalMove, "there is no Gate Card" unless @ledger.gate
      raise IllegalMove, "the Gate Card can't be opened now" unless @ledger.gate_state == :closed
      raise IllegalMove, "only the player who set the Gate Card can open it" unless can_open_gate?(seat)
      raise IllegalMove, "opening the Gate Card is blocked" if action_blocked?(seat, :gate)

      threats = pending_against(seat)
      move = record(Move.new(number: @ledger.next_number, seat: seat, type: :open_gate))
      apply_gate_effects(seat, move)
      after_effect_action(seat, move, threats)
    end

    # Bring in the support piece: 1 action, no card, no cap used. Its power merges
    # first, then its built-in effects apply, and only then are the totals compared,
    # so it can answer a threat just like a defense.
    def bring_in(seat)
      begin_action(seat)
      raise IllegalMove, "there is no support piece to bring in" unless @supports[seat]
      raise IllegalMove, "the support piece was already brought in" unless piece_available?(seat)
      raise IllegalMove, "bringing in a support piece is blocked" if action_blocked?(seat, :bring_in)

      threats = pending_against(seat)
      wearer = @ledger.unit(seat)
      move = record(Move.new(number: @ledger.next_number, seat: seat, type: :bring_in, unit_id: wearer.id))
      EffectResolver.apply(move, @supports[seat], seat, @ledger)
      pending = threats.find { |t| t.target == wearer }&.move
      EffectResolver.soften_pending_attack(move, @supports[seat], wearer, pending, @ledger)
      @hands[wearer.id].add_extras(@supports[seat].cards)
      after_effect_action(seat, move, threats)
    end

    # Throw in the Trap or second Bakugan: 1 action. It arrives as an independent
    # unit with its own hand. It changes no totals, so it can't answer a threat.
    def throw_in(seat)
      begin_action(seat)
      raise IllegalMove, "there is no Trap or second Bakugan to throw in" unless @add_ons[seat]
      raise IllegalMove, "it was already thrown in" unless add_on_available?(seat)
      raise IllegalMove, "throwing in is blocked" if action_blocked?(seat, :throw)

      threats = pending_against(seat)
      record(Move.new(number: @ledger.next_number, seat: seat, type: :throw, unit_id: @add_ons[seat].unit.id))
      return answer_failed(seat, threats, :failed_response) if threats.any?

      wrap_up_action
    end

    # Pool the seat's units into one total, for 1 action. Combined units are
    # compared as one, and are defeated together. The pool lasts until the round ends.
    def combine(seat)
      begin_action(seat)
      raise IllegalMove, "there are not two units to combine" unless can_combine?(seat)
      raise IllegalMove, "combining is blocked" if action_blocked?(seat, :combine)

      threats = pending_against(seat)
      ids = units_in_fight(seat).map(&:id)
      move = record(Move.new(number: @ledger.next_number, seat: seat, type: :combine, unit_id: ids.first))
      @combined[seat] = ids
      after_effect_action(seat, move, threats)
    end

    # target_move:  which opponent ability a nullify aims at (default: their latest)
    # warp_to:      for Time Warp, the move number to rewind to
    # target_unit:  the opposing unit an attack is aimed at (default: their main unit)
    # for_unit:     the own unit a self effect is for (default: the unit under threat,
    #               if answering one, else the unit that owns the card)
    def play_ability(seat, card, target_move: nil, warp_to: nil, target_unit: nil, for_unit: nil)
      begin_action(seat)
      card = find_in_hand(seat, card)
      raise IllegalMove, "#{card.name} is blocked" if card_blocked?(seat, card) && playable?(seat, card, blocks: false)
      raise IllegalMove, "#{card.name} can't be played right now" unless playable?(seat, card)

      owner = hand_owner(seat, card)
      voids, ability_target = voids_for(seat, card, target_move)
      warp = warp_for(card, warp_to)
      threats = pending_against(seat)
      context = context_for(seat, card, owner, threats, target_unit, for_unit)

      consume(seat, owner, card)

      if threats.any? && !card.defends?
        # A pure attack can't answer a threat. It is recorded, but never resolves.
        record(Move.new(number: @ledger.next_number, seat: seat, type: :ability, card: card, unit_id: owner.id))
        return answer_failed(seat, threats, :failed_response)
      end

      move = record(Move.new(number: @ledger.next_number, seat: seat, type: :ability,
                             card: card, voids: voids, warp_to: warp, target_move: ability_target,
                             unit_id: owner.id, target_unit_id: context.target_unit.id,
                             for_unit_id: context.self_unit.id))
      EffectResolver.apply(move, card, seat, @ledger, context)
      apply_revives(seat, card, move)
      after_effect_action(seat, move, threats, owner: owner, context: context)
    end

    # --- helpers for the computer player and the UI -----------------------

    def options(seat)
      list = [{ kind: :skip }]
      list << { kind: :open_gate } if gate_openable_by?(seat) && !action_blocked?(seat, :gate)
      list << { kind: :bring_in } if piece_available?(seat) && !action_blocked?(seat, :bring_in)
      list << { kind: :throw } if add_on_available?(seat) && !action_blocked?(seat, :throw)
      list << { kind: :combine } if can_combine?(seat) && !action_blocked?(seat, :combine)

      playable_cards(seat).each do |card|
        owner = hand_owner(seat, card)
        warps = card.effects.any? { |e| e.op == :time_warp } ? (0...@ledger.next_number).to_a : [nil]
        targets = target_choices(seat, card)
        fors = for_choices(seat, card, owner)

        warps.each do |point|
          targets.each do |target|
            fors.each do |own|
              option = { kind: :ability, card: card }
              option[:warp_to] = point if point
              option[:target_unit] = target.id if target
              option[:for_unit] = own.id if own
              list << option
            end
          end
        end
      end
      list
    end

    def perform(seat, option)
      case option[:kind]
      when :skip then skip(seat)
      when :open_gate then open_gate(seat)
      when :bring_in then bring_in(seat)
      when :throw then throw_in(seat)
      when :combine then combine(seat)
      when :ability
        play_ability(seat, option[:card], target_move: option[:target_move], warp_to: option[:warp_to],
                                          target_unit: option[:target_unit], for_unit: option[:for_unit])
      else raise ArgumentError, "unknown option: #{option[:kind]}"
      end
    end

    def deep_copy
      Marshal.load(Marshal.dump(self))
    end

    # A copy for `seat` to think with: the other player's hands are replaced by one
    # unknown card, so nothing hidden can leak into the computer's decisions. The
    # unknown card keeps the opponent "able to play" until they hit the public
    # 6-ability cap, which is all a human could tell from the table.
    def masked_for(seat)
      copy = deep_copy
      copy.mask_hands!(BakuganEngine.opponent_of(seat))
      copy.mask_gate!(seat)
      copy
    end

    # The moves as plain data: enough to rebuild this battle later with #replay.
    def log_entries
      moves.map do |m|
        { seat: m.seat, kind: m.type, card_id: m.card&.id,
          target_move: m.target_move, warp_to: m.warp_to,
          target_unit: m.target_unit_id, for_unit: m.for_unit_id }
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
        when :throw then throw_in(seat)
        when :combine then combine(seat)
        when :ability
          play_ability(seat, entry[:card_id], target_move: entry[:target_move], warp_to: entry[:warp_to],
                                              target_unit: entry[:target_unit], for_unit: entry[:for_unit])
        else raise ArgumentError, "unknown move kind: #{entry[:kind]}"
        end
      end
      self
    end

    protected

    # A closed Gate Card that the other player set is unknown to `seat`.
    def mask_gate!(seat)
      gate = @ledger.gate
      return unless gate && gate.setter && gate.setter != seat && @ledger.gate_state == :closed

      @ledger.hide_gate!
    end

    def mask_hands!(seat)
      unknown = Card.new(id: -1, name: "unknown card", categories: [:spell])
      units = @ledger.field_units(seat) + [@add_ons[seat]&.unit].compact
      units.uniq.each_with_index do |unit, index|
        entries = index.zero? ? [Hand::Entry.new(unknown, :spell)] : []
        @hands[unit.id] = Hand.new(entries: entries, reserve: [])
      end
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

    # The unit of this seat whose hand holds the card (a defeated unit's cards are gone).
    def hand_owner(seat, card_or_id)
      id = card_or_id.respond_to?(:id) ? card_or_id.id : card_or_id
      units_in_fight(seat).find { |unit| cards_in(unit).any? { |c| c.id == id } }
    end

    def find_in_hand(seat, card_or_id)
      owner = hand_owner(seat, card_or_id)
      raise(IllegalMove, "that card is not in #{seat}'s hand") unless owner

      id = card_or_id.respond_to?(:id) ? card_or_id.id : card_or_id
      cards_in(owner).find { |c| c.id == id }
    end

    # Using a card spends it, whatever happens to its effects later. Counters
    # only ever go up: a nullified or time-warped card still counts.
    def consume(seat, owner, card)
      @hands[owner.id].play(card)
      @abilities_used[seat] += card.counts_as
      @attacks_used[seat] += 1 if card.attack?
      played_ids(owner) << card.id
    end

    def played_ids(unit)
      @played_ids[unit.id] ||= []
    end

    def support_card?(seat, card)
      piece = @supports[seat]
      !piece.nil? && piece.cards.any? { |c| c.id == card.id }
    end

    # A nullify with no chosen target aims at the attack that threatens you, if
    # there is one, and otherwise at the opponent's latest ability.
    def default_nullify_target(seat)
      threat = pending_against(seat).max_by { |t| entity_power(t.attacker) }
      return threat.move if threat

      @ledger.latest_active(seat: BakuganEngine.opponent_of(seat), type: :ability)
    end

    # The opponent's abilities that a nullify could be aimed at, newest first.
    def nullify_targets(seat)
      opponent = BakuganEngine.opponent_of(seat)
      @ledger.moves.select { |m| m.type == :ability && m.seat == opponent && @ledger.active?(m) }.reverse
    end
    public :default_nullify_target, :nullify_targets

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

    # --- who a card is aimed at ------------------------------------------

    def unit_by_id(seat, id, what)
      unit = id && units_in_fight(seat).find { |u| u.id == id }
      raise IllegalMove, "#{what} is not a unit that can be chosen" if id && unit.nil?

      unit
    end

    def context_for(seat, card, owner, threats, target_unit, for_unit)
      opponent = BakuganEngine.opponent_of(seat)
      target = unit_by_id(opponent, target_unit, "the target") || units_in_fight(opponent).first
      under_threat = threats.first&.target if card.defends?
      own = unit_by_id(seat, for_unit, "that unit") || under_threat || owner
      EffectResolver::Context.new(self_unit: own, target_unit: target,
                                  own_units: units_in_fight(seat), their_units: units_in_fight(opponent))
    end

    # Which opposing units a card could be aimed at (nil = no choice to make).
    def target_choices(seat, card)
      aimed = card.effects.any? { |e| e.side == :opponent && e.scope == :one && NUMERIC.include?(e.op) }
      choices = units_in_fight(BakuganEngine.opponent_of(seat))
      aimed && choices.length > 1 ? choices : [nil]
    end

    # Which own unit a card could be played for (nil = no choice). Under threat, a
    # self effect can be pointed at any threatened unit.
    def for_choices(seat, card, owner)
      helps = card.effects.any? { |e| e.side == :self && e.scope == :one && NUMERIC.include?(e.op) }
      threatened = threatened_units(seat)
      return [nil] unless helps && card.defends? && threatened.length > 1

      threatened
    end

    NUMERIC = [:add, :subtract, :transfer, :set].freeze

    # --- revive, multiply ----------------------------------------------------

    # What a revive would bring back: [owner unit, card] for a card, the unit for a unit.
    def revive_target(seat, effect, before: nil)
      case effect.param(:what)
      when "unit"
        id = @defeated.reverse.find { |uid| @ledger.unit_by_id(uid)&.seat == seat && !revived_now?(uid) }
        id && @ledger.unit_by_id(id)
      when "card"
        category = effect.param(:category)&.to_sym
        @ledger.moves.reverse_each do |m|
          next unless m.type == :ability && m.seat == seat
          next if before && m.number >= before

          card = m.card
          next if card.effects.any? { |e| e.op == :revive }
          next if category && !card.categories.include?(category)

          owner = units_in_fight(seat).find { |u| u.id == m.unit_id }
          next unless owner
          next if cards_in(owner).any? { |c| c.id == card.id }

          return [owner, card]
        end
        nil
      end
    end

    def multiplies_something?(seat, effect)
      return true if effect.param(:of) == "power"

      owner = effect.param(:of) == "own_last" ? seat : BakuganEngine.opponent_of(seat)
      @ledger.moves.any? { |m| m.type == :ability && m.seat == owner && @ledger.active?(m) && m.contributions.any? }
    end

    # The Gate Card's own effects, worked out as it opens. They act for the setter, who is
    # the only one who can open it.
    def apply_gate_effects(opener, move)
      gate = @ledger.gate
      return if gate.effects.empty?

      gate.effects.each do |effect|
        acting = gate.setter || opener
        one = GateEffectSource.new([effect])
        EffectResolver.apply(move, one, acting, @ledger, gate_context(acting))
        apply_revives(acting, one, move)
      end
    end

    # Who a Gate Card effect lands on: the acting seat's main unit still in the fight (or, if it
    # has fallen, whichever is left) against the opponent's.
    def gate_context(seat)
      mine = units_in_fight(seat)
      theirs = units_in_fight(BakuganEngine.opponent_of(seat))
      EffectResolver::Context.new(self_unit: mine.first, target_unit: theirs.first, own_units: mine, their_units: theirs)
    end

    # Revive effects need the hands and the defeat list, so they are applied here.
    def apply_revives(seat, card, move)
      card.effects.select { |e| e.op == :revive }.each do |effect|
        found = revive_target(seat, effect, before: move.number)
        next unless found

        if effect.param(:what) == "card"
          owner, revived = found
          @hands[owner.id].add_revived(revived, move.number)
        else
          unit = found
          @revived[unit.id] = move.number
          target = effect.amount || (@ledger.base_level_of(unit) + @ledger.gate_bonus_of(unit))
          delta = target - @ledger.power_of(unit)
          move.contributions << Move::Contribution.new(seat, delta, unit.id) unless delta.zero?
        end
      end
    end

    # --- threats ---------------------------------------------------------

    def pending_against(seat)
      @threats.select { |t| t.target.seat == seat && threat_active?(t) }
    end

    # Still part of the battle: its attack counts and both units are in the fight.
    def threat_alive?(threat)
      return false unless @ledger.active?(threat.move)

      !(defeated?(threat.attacker) || defeated?(threat.target))
    end

    def threat_active?(threat)
      return false unless threat_alive?(threat)
      return false if threat.answered_by && @ledger.active?(@ledger.find(threat.answered_by))

      entity_power(threat.attacker) > entity_power(threat.target)
    end

    # The units that fight as one with `unit` (itself, or its combined group).
    def entity_units(unit)
      ids = @combined[unit.seat]
      return [unit] unless ids&.include?(unit.id)

      units_in_fight(unit.seat).select { |u| ids.include?(u.id) }
    end

    def entity_power(unit)
      entity_units(unit).sum { |u| power_of(u) }
    end

    # After a move that has effects (an ability, opening the Gate Card, bringing in
    # a piece, combining). `threats` are the ones the player was facing before it.
    def after_effect_action(seat, move, threats, owner: nil, context: nil)
      if threats.any?
        still = threats.select { |t| threat_active?(t) }
        return answer_failed(seat, still, :failed_response) if still.length == threats.length

        (threats - still).each { |t| t.answered_by = move.number }
      end

      if move.type == :ability && move.card.attack? && @ledger.active?(move)
        targets = context.their_units.select { |u| context.target_unit == u || attack_hits_all?(move.card) }
        targets.each do |target|
          threat = Threat.new(move, owner, target)
          @threats << threat if threat_active?(threat)
        end
      end
      @threats.select! { |t| threat_alive?(t) }

      wrap_up_action
    end

    def attack_hits_all?(card)
      card.effects.any? { |e| e.side == :opponent && e.scope == :all }
    end

    # The player did not answer these threats: see #resolve_failed. Then the action
    # is over like any other.
    def answer_failed(seat, threats, reason)
      resolve_failed(threats, reason)
      return self if finished?

      wrap_up_action
    end

    # Each threatened unit (or combined group) is defeated by the margin it is
    # behind. A margin of 0 is a tie, which ends the round. The round also ends once
    # a side has no unit left.
    def resolve_failed(threats, reason)
      groups = threats.group_by { |t| entity_units(t.target).map(&:id).sort }.values
      groups.each do |group|
        threat = group.max_by { |t| entity_power(t.attacker) }
        margin = entity_power(threat.attacker) - entity_power(threat.target)
        return finish_round(reason) if margin <= 0

        defeat(entity_units(threat.target), margin, reason)
      end

      finish_round(reason) if SEATS.any? { |s| units_in_fight(s).empty? }
    end

    def defeat(units, margin, reason)
      # A unit that was revived and is beaten again loses once more, not twice: the old record goes.
      again = units.map(&:id) & @revived.keys
      @outcomes.reject! { |o| (o.loser_unit & again).any? }
      again.each { |id| @revived.delete(id) }

      @outcomes << Outcome.new(loser: units.first.seat, margin: margin,
                               loser_unit: units.map(&:id), reason: reason)
      units.each { |unit| @defeated << unit.id unless @defeated.include?(unit.id) }
      @combined.delete(units.first.seat) if units.any? { |u| @combined[u.seat]&.include?(u.id) }
      @threats.reject! { |t| defeated?(t.attacker) || defeated?(t.target) }
    end

    def wrap_up_action
      # Opening the Gate Card, bringing a piece in and throwing a unit in are actions
      # too, so while any is left the battle can go on.
      gate_openable = @ledger.gate && @ledger.gate_state == :closed
      more_to_do = SEATS.any? { |s| piece_available?(s) || add_on_available?(s) }
      if !gate_openable && !more_to_do && SEATS.none? { |s| playable_cards(s, blocks: false).any? }
        return finish_by_pairing(:caps_exhausted)
      end

      @actions_left -= 1
      if @actions_left <= 0
        # Turn over: threats the player left unanswered are lost.
        leftover = pending_against(@current_seat)
        resolve_failed(leftover, :failed_response) if leftover.any?
        return self if finished?

        @current_seat = BakuganEngine.opponent_of(@current_seat)
        @actions_left = ACTIONS_PER_TURN
      end
      self
    end

    # --- ending the battle -----------------------------------------------

    # Match the units still fighting highest against highest, second against
    # second; each pair settles on its own (a unit with no partner is unopposed).
    def finish_by_pairing(reason)
      sides = SEATS.to_h do |seat|
        entities = units_in_fight(seat).group_by { |u| entity_units(u).map(&:id).sort }.values
        [seat, entities.map { |group| { id: group.first.id, units: entity_units(group.first), power: entity_power(group.first) } }]
      end

      UnitPairing.match(sides).each do |pair|
        next if pair.loser.nil? || pair.margin <= 0

        entity = sides[pair.loser].find { |e| e[:id] == pair.loser_unit }
        defeat(entity[:units], pair.margin, reason)
      end
      finish_round(reason)
    end

    # The round's overall result, from every unit that was defeated: the side that
    # lost less wins, and the margin is the difference. (A 1v1 round has at most
    # one defeat, so this is simply that margin.)
    def finish_round(reason)
      lost = SEATS.to_h { |seat| [seat, outcomes.select { |o| o.loser == seat }.sum(&:margin)] }
      difference = lost[:p1] - lost[:p2]
      @result =
        if difference.zero?
          Result.new(outcome: :tie, winner: nil, loser: nil, margin: 0, reason: reason)
        else
          loser = difference > 0 ? :p1 : :p2
          Result.new(outcome: :win, winner: BakuganEngine.opponent_of(loser), loser: loser,
                     margin: difference.abs, reason: reason)
        end
      self
    end
  end
end
