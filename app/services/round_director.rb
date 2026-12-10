# Runs the flow around a round: each player secretly picks a roster, the round
# starts once both picks are in, and the computer plays its side.
#
# A pick is a plain hash:
#   { "main" => owned_bakugan_id, "add_on" => "none" | "piece:<id>" | "unit:<id>",
#     "gate_card" => gate_card_id (only for the player setting the Gate Card) }
class RoundDirector
  class InvalidPick < StandardError; end

  # Safety valve: a round can't have more moves than this many computer turns in a row.
  MAX_COMPUTER_MOVES = 200

  # --- picks ------------------------------------------------------------

  def self.picks_for(game, user)
    game.pending_picks[user.id.to_s]
  end

  # Saves one player's pick (checked at once, so a bad pick can't wait until the
  # round starts). Starts the round when both picks are in. Returns the round
  # session if one started, or nil if we are still waiting for the other player.
  def self.submit_pick!(game, user, pick)
    game_player = game.game_player_for(user)
    check_pick!(game, game_player, pick)

    game.update!({ :pending_picks => game.pending_picks.merge(user.id.to_s => pick) })
    add_computer_pick!(game)
    start_round!(game) if both_picked?(game)
  end

  def self.both_picked?(game)
    game.game_players.all? { |gp| game.pending_picks.key?(gp.user_id.to_s) }
  end

  def self.check_pick!(game, game_player, pick)
    user = game_player.user
    main = user.owned_bakugans.find_by({ :id => pick["main"] })
    raise InvalidPick, "pick one of your own Bakugan as the main Bakugan" unless main
    raise InvalidPick, "a Trap can't be the main Bakugan" if main.bakugan.trap?

    add_on = parse_add_on(pick["add_on"])
    case add_on&.first
    when :piece
      piece = OwnedSupportPiece.find_by({ :id => add_on.last })
      raise InvalidPick, "that support piece isn't attached to #{main.bakugan.name}" unless piece && piece.owned_bakugan_id == main.id
    when :unit
      extra = user.owned_bakugans.find_by({ :id => add_on.last })
      raise InvalidPick, "pick one of your own Bakugan or Traps as the add-on" unless extra
      raise InvalidPick, "the add-on can't be the main Bakugan" if extra.id == main.id
    end

    return unless game_player == game.next_setter

    gate = user.owned_gate_cards.find_by({ :gate_card_id => pick["gate_card"] })
    raise InvalidPick, "you set the Gate Card this round: pick one you own" unless gate
  end

  def self.parse_add_on(value)
    kind, id = value.to_s.split(":")
    return nil unless %w[piece unit].include?(kind) && id.present?

    [kind.to_sym, id.to_i]
  end

  # The computer chooses at random as soon as the human has chosen.
  def self.add_computer_pick!(game)
    game.game_players.includes(:user).each do |game_player|
      next unless game_player.user.is_computer
      next if game.pending_picks.key?(game_player.user_id.to_s)

      pick = computer_pick(game_player.user, game_player == game.next_setter)
      game.update!({ :pending_picks => game.pending_picks.merge(game_player.user_id.to_s => pick) })
    end
  end

  def self.computer_pick(user, setting)
    owned = user.owned_bakugans.includes(:bakugan, :owned_support_pieces).to_a
    main = owned.reject { |o| o.bakugan.trap? }.sample
    options = ["none"]
    options += main.owned_support_pieces.map { |piece| "piece:#{piece.id}" }
    options += (owned - [main]).map { |o| "unit:#{o.id}" }

    pick = { "main" => main.id, "add_on" => options.sample }
    pick["gate_card"] = user.owned_gate_cards.to_a.sample&.gate_card_id if setting
    pick
  end

  # --- starting ----------------------------------------------------------

  def self.start_round!(game)
    setter = game.next_setter
    units = {}
    supports = {}
    add_ons = {}

    game.game_players.each do |game_player|
      pick = game.pending_picks.fetch(game_player.user_id.to_s)
      units[game_player] = game_player.user.owned_bakugans.find(pick["main"])
      kind, id = parse_add_on(pick["add_on"])
      supports[game_player] = OwnedSupportPiece.find(id) if kind == :piece
      add_ons[game_player] = game_player.user.owned_bakugans.find(id) if kind == :unit
    end

    gate = GateCard.find(game.pending_picks.fetch(setter.user_id.to_s).fetch("gate_card"))
    session = RoundSession.start!(game: game, setter: setter, gate_card: gate,
                                  units: units, supports: supports, add_ons: add_ons)
    game.update!({ :pending_picks => {} })
    run_computer!(session)
    session
  end

  # --- the computer's turns ----------------------------------------------

  # Plays every move the computer owes, until it is a human's turn or the round ends.
  def self.run_computer!(session)
    computer = BakuganEngine::ComputerPlayer.new
    count = 0

    until session.finished?
      seat = session.battle.current_seat
      player = session.game_player_for(seat)
      break unless player.user.is_computer

      session.act_option!(player, computer.choose(session.battle, seat))
      count += 1
      raise "the computer played #{MAX_COMPUTER_MOVES} moves in a row" if count > MAX_COMPUTER_MOVES
    end
    session
  end
end
