# Connects the rules engine to the database for one round.
#
# The idea: the database stores the round's *inputs* (the seed and the list of
# moves). To act, we rebuild the engine's Battle by replaying those moves, apply
# the new move, then save the new move and refresh the cached columns
# (G-Power, counters, hands, voided moves, Life Gauges).
#
# Seats: inside a round, the player who set the Gate Card is engine seat :p1
# and the other player is :p2. (Game-level seats "p1"/"p2" are separate.)
#
# For now a round is one main Bakugan per player (1v1). Traps, second Bakugan
# and support pieces come in once the engine's Battle supports them.
class RoundSession
  # Raised when a round can't be started (wrong setter, not your Bakugan, ...).
  class CannotStart < StandardError; end

  attr_reader :round, :battle

  # The cards a Bakugan brings today, in a fixed order (the hand is dealt from it).
  def self.catalog_pool(owned_bakugan)
    owned_bakugan.bakugan.abilities.includes(:effects, :gate_unlocks).order(:id).map(&:to_engine_card)
  end

  # units: { game_player => owned_bakugan }, one main Bakugan for each player.
  # supports: { game_player => owned_support_piece }, optional, one per player at most.
  def self.start!(game:, setter:, gate_card:, units:, supports: {})
    check_can_start!(game, setter, gate_card, units, supports)

    round = nil
    ApplicationRecord.transaction do
      number = game.rounds.count + 1
      round = Round.create!({ :game => game, :number => number, :setter => setter, :gate_card => gate_card })

      units.each do |game_player, owned_bakugan|
        piece = supports[game_player]
        round_player = RoundPlayer.create!({ :round => round, :game_player => game_player })
        RoundUnit.create!({ :round_player => round_player, :owned_bakugan => owned_bakugan, :role => "main",
                            :base_g_power => owned_bakugan.bakugan.base_g_power,
                            :card_pool => catalog_pool(owned_bakugan).map(&:to_h),
                            :owned_support_piece => piece,
                            :support_snapshot => piece && piece.support_piece.to_engine_piece.to_h,
                            :current_g_power => owned_bakugan.bakugan.base_g_power })
      end
    end

    session = load(round)
    session.sync!
    session
  end

  # The rules of who may start a round, with what.
  def self.check_can_start!(game, setter, gate_card, units, supports = {})
    fail_start("the game is over") unless game.status == "active"
    fail_start("the last round is still being played") if game.current_round
    fail_start("it is the other player's turn to set the Gate Card") unless setter == game.next_setter
    fail_start("a Gate Card is required") unless gate_card
    unless OwnedGateCard.exists?({ :user_id => setter.user_id, :gate_card_id => gate_card.id })
      fail_start("#{setter.user.username} doesn't own #{gate_card.name}")
    end
    fail_start("each player needs one main Bakugan") unless units.keys.sort_by(&:id) == game.game_players.sort_by(&:id)

    units.each do |game_player, owned_bakugan|
      fail_start("#{owned_bakugan.bakugan.name} isn't owned by #{game_player.user.username}") if owned_bakugan.user_id != game_player.user_id
      fail_start("a Trap can't be the main Bakugan") if owned_bakugan.bakugan.trap?
    end

    supports.each do |game_player, owned_piece|
      unit = units.fetch(game_player) { fail_start("that player isn't in this round") }
      unless owned_piece.owned_bakugan_id == unit.id
        fail_start("#{owned_piece.support_piece.name} isn't attached to #{unit.bakugan.name}")
      end
    end
  end

  def self.fail_start(message)
    raise CannotStart, message
  end
  private_class_method :fail_start

  def self.load(round)
    new(round)
  end

  def initialize(round)
    @round = round
    @players = {
      p1: round.round_players.detect { |rp| rp.game_player_id == round.setter_id },
      p2: round.round_players.detect { |rp| rp.game_player_id != round.setter_id }
    }
    @battle = rebuild_battle
  end

  # --- reading ----------------------------------------------------------

  def seat_of(game_player)
    game_player.id == round.setter_id ? :p1 : :p2
  end

  def game_player_for(seat)
    @players.fetch(seat).game_player
  end

  def unit_for(seat)
    @players.fetch(seat).round_units.first
  end

  def finished?
    battle.finished?
  end

  # The cards in a player's hand. Only ever show this to that player.
  def hand_for(game_player)
    unit_for(seat_of(game_player)).round_abilities.where({ :state => "in_hand" }).includes(:ability)
  end

  # --- acting -----------------------------------------------------------

  # kind: "skip", "open_gate", "bring_in" (the support piece) or "ability"
  def act!(game_player, kind:, ability_id: nil, target_move: nil, warp_to: nil)
    seat = seat_of(game_player)
    raise BakuganEngine::IllegalMove, "it is not your turn" unless seat == battle.current_seat

    Round.transaction do
      battle.perform(seat, { :kind => kind.to_sym, :card => ability_id,
                             :target_move => target_move, :warp_to => warp_to })
      save_new_move!(seat)
      sync!
      settle! if battle.finished?
    end
    self
  end

  # For the computer player: it picks an engine option, this saves it.
  def act_option!(game_player, option)
    act!(game_player, kind: option[:kind], ability_id: option[:card]&.id,
                      target_move: option[:target_move], warp_to: option[:warp_to])
  end

  # --- saving -----------------------------------------------------------

  # Refresh every cached column from the engine. Safe to call any time.
  def sync!
    sync_voided_moves!
    sync_units!
    sync_counters!
    sync_gate!
    sync_hands!
  end

  private

  def seed
    (round.game.seed || 0) + round.number
  end

  def rebuild_battle
    units = {}
    pools = {}
    supports = {}
    gate = round.gate_card&.to_engine_gate

    BakuganEngine::SEATS.each do |seat|
      unit = unit_for(seat)
      units[seat] = unit.to_engine_unit(seat)
      # Order matters: the hand is drawn from the seed, so the pool must come in a fixed order.
      pools[seat] = pool_for(unit)
      supports[seat] = BakuganEngine::SupportPiece.from_h(unit.support_snapshot) if unit.support_snapshot.present?
    end

    battle = BakuganEngine::BattleSetup.build(units: units, pools: pools, gate: gate, seed: seed, supports: supports)
    battle.replay(saved_entries)
  end

  # The unit's cards as they were when the round started (saved data, in order).
  # Rounds saved before this existed fall back to the live catalog.
  def pool_for(unit)
    saved = unit.card_pool
    return saved.map { |data| BakuganEngine::Card.from_h(data) } if saved.present?

    self.class.catalog_pool(unit.owned_bakugan)
  end

  # The saved moves, as the plain data the engine can replay.
  def saved_entries
    moves = round.moves.order(:number).includes(:game_player, :target_move)
    moves.map do |move|
      { :seat => seat_of(move.game_player), :kind => move.action_type.to_sym, :card_id => move.ability_id,
        :target_move => move.target_move&.number, :warp_to => move.warp_to }
    end
  end

  def save_new_move!(seat)
    engine_move = battle.moves.last
    target = engine_move.target_move && round.moves.find_by({ :number => engine_move.target_move })

    move = Move.create!({ :round => round, :game_player => game_player_for(seat),
                          :number => engine_move.number, :action_type => engine_move.type.to_s,
                          :ability_id => engine_move.card&.id, :round_unit => unit_for(seat),
                          :target_unit => unit_for(BakuganEngine.opponent_of(seat)),
                          :target_move => target, :warp_to => engine_move.warp_to })

    engine_move.contributions.each do |c|
      ActiveEffect.create!({ :move => move, :source_unit => unit_for(seat), :target_unit => unit_for(c.seat),
                             :resolved_amount => c.amount })
    end
  end

  # A move is "voided" when a nullify or Time Warp has cancelled it. That can
  # change back and forth (a nullifier can itself be nullified), so recheck all.
  def sync_voided_moves!
    moves = round.moves.reload.to_a
    ids = moves.to_h { |m| [m.number, m.id] }
    moves.each do |move|
      voider = battle.moves[move.number - 1].voided_by
      wanted = voider && ids[voider]
      move.update!({ :voided_by_id => wanted }) if move.voided_by_id != wanted
    end
  end

  def sync_units!
    BakuganEngine::SEATS.each do |seat|
      merged = battle.ledger.piece_active?(seat) ? battle.supports[seat].power : 0
      unit_for(seat).update!({ :current_g_power => battle.power(seat), :piece_g_power => merged })
    end
  end

  def sync_counters!
    BakuganEngine::SEATS.each do |seat|
      actions = if battle.finished? then 0
                elsif seat == battle.current_seat then battle.actions_left
                else BakuganEngine::ACTIONS_PER_TURN
                end
      @players.fetch(seat).update!({ :attacks_used => battle.attacks_used[seat],
                                     :abilities_used => battle.abilities_used[seat],
                                     :actions_left => actions })
    end
  end

  def sync_gate!
    state = battle.ledger.gate_state
    round.update!({ :gate_opened => state == :open, :gate_nullified => state == :nullified })
  end

  # Rewrite each unit's hand rows from the engine's view of its cards.
  def sync_hands!
    BakuganEngine::SEATS.each do |seat|
      unit = unit_for(seat)
      state = battle.hand_state(seat)
      unit.round_abilities.destroy_all

      state[:in_hand].each do |ability_id, slot|
        RoundAbility.create!({ :round_unit => unit, :ability_id => ability_id, :state => "in_hand",
                               :slot_category => slot.to_s })
      end
      state[:reserve].each_with_index do |ability_id, position|
        RoundAbility.create!({ :round_unit => unit, :ability_id => ability_id, :state => "reserve",
                               :position => position })
      end
      state[:played].each do |ability_id|
        RoundAbility.create!({ :round_unit => unit, :ability_id => ability_id, :state => "played" })
      end
    end
  end

  # The battle just ended: apply Life Gauge loss, capture, and game over.
  def settle!
    result = battle.result
    gauges = BakuganEngine::SEATS.to_h { |seat| [seat, game_player_for(seat).life_gauge] }
    settlement = BakuganEngine::Resolution.settle([result], gauges)

    BakuganEngine::SEATS.each do |seat|
      game_player_for(seat).update!({ :life_gauge => settlement.gauges[seat] })
    end
    round.update!({ :status => "finished", :ended_reason => result.reason.to_s })

    settlement.captured_seats.each do |loser_seat|
      winner = game_player_for(BakuganEngine.opponent_of(loser_seat)).user
      unit_for(loser_seat).owned_bakugan.captured_by!(winner, game: round.game, margin: result.margin)
    end

    return unless settlement.game_over

    winner_user = settlement.winner && game_player_for(settlement.winner).user
    round.game.update!({ :status => "finished", :result => settlement.game_result.to_s, :winner => winner_user })
  end
end
