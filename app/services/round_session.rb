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
# Each player brings a main Bakugan and at most one add-on: a support piece
# (Battle Gear, Mobile Assault), a Trap, or a second Bakugan. Round units are the
# engine's units, and their ids are the engine's unit ids.
class RoundSession
  # Raised when a round can't be started (wrong setter, not your Bakugan, ...).
  class CannotStart < StandardError; end

  attr_reader :round, :battle

  # The cards a Bakugan brings today, in a fixed order (the hand is dealt from it).
  def self.catalog_pool(owned_bakugan)
    owned_bakugan.bakugan.abilities.includes(:effects, :gate_unlocks).order(:id).map(&:to_engine_card)
  end

  # units: { game_player => owned_bakugan }, one main Bakugan for each player.
  # supports: { game_player => owned_support_piece }, optional.
  # add_ons:  { game_player => owned_bakugan }, a Trap or second Bakugan, optional.
  # A player brings at most one add-on, so a player can't have both of these.
  def self.start!(game:, setter:, gate_card:, units:, supports: {}, add_ons: {})
    check_can_start!(game, setter, gate_card, units, supports, add_ons)

    round = nil
    ApplicationRecord.transaction do
      number = game.rounds.count + 1
      round = Round.create!({ :game => game, :number => number, :setter => setter, :gate_card => gate_card,
                              :gate_snapshot => gate_card.to_engine_gate(setter: :p1).to_h })

      units.each do |game_player, owned_bakugan|
        piece = supports[game_player]
        round_player = RoundPlayer.create!({ :round => round, :game_player => game_player })
        RoundUnit.create!({ :round_player => round_player, :owned_bakugan => owned_bakugan, :role => "main",
                            :base_g_power => owned_bakugan.bakugan.base_g_power,
                            :card_pool => catalog_pool(owned_bakugan).map(&:to_h),
                            :owned_support_piece => piece,
                            :support_snapshot => piece && piece.support_piece.to_engine_piece.to_h,
                            :current_g_power => owned_bakugan.bakugan.base_g_power })

        extra = add_ons[game_player]
        next unless extra

        RoundUnit.create!({ :round_player => round_player, :owned_bakugan => extra, :role => "add_on",
                            :base_g_power => extra.bakugan.base_g_power,
                            :card_pool => catalog_pool(extra).map(&:to_h),
                            :current_g_power => extra.bakugan.base_g_power })
      end
    end

    session = load(round)
    session.log_setup_moves!
    session.sync!
    session
  end

  # The rules of who may start a round, with what.
  def self.check_can_start!(game, setter, gate_card, units, supports = {}, add_ons = {})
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

    add_ons.each do |game_player, extra|
      main = units.fetch(game_player) { fail_start("that player isn't in this round") }
      fail_start("#{extra.bakugan.name} isn't owned by #{game_player.user.username}") if extra.user_id != game_player.user_id
      fail_start("#{extra.bakugan.name} is already the main Bakugan") if extra.id == main.id
      fail_start("a player brings only one add-on: a support piece, a Trap or a second Bakugan") if supports.key?(game_player)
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

  # In the engine the player who sets the Gate Card is always :p1 and the other is :p2
  # (which is not the same thing as GamePlayer#seat, who started the game).
  def seat_of(game_player)
    game_player.id == round.setter_id ? :p1 : :p2
  end

  def game_player_for(seat)
    @players.fetch(seat).game_player
  end

  # The seat's main unit (the round_units row).
  def unit_for(seat)
    units_for(seat).detect { |unit| unit.role == "main" }
  end

  # Every unit of the seat, main first (a Trap or second Bakugan is thrown in later).
  def units_for(seat)
    @players.fetch(seat).round_units.sort_by { |unit| [unit.role == "main" ? 0 : 1, unit.id] }
  end

  # A round unit by id (the engine's unit ids are these ids).
  def round_unit(unit_id)
    BakuganEngine::SEATS.flat_map { |seat| units_for(seat) }.detect { |unit| unit.id == unit_id }
  end

  def finished?
    battle.finished?
  end

  # The cards in a player's hand: every unit still fighting, none that has been
  # defeated or is still waiting to be thrown in. Only ever show this to that player.
  def hand_for(game_player)
    ids = battle.units_in_fight(seat_of(game_player)).map(&:id)
    RoundAbility.where({ :round_unit_id => ids, :state => "in_hand" }).includes(:ability, :round_unit)
  end

  # --- acting -----------------------------------------------------------

  # kind: "skip", "open_gate", "bring_in" (the support piece), "throw" (the Trap or
  # second Bakugan), "combine" or "ability".
  # target_unit / for_unit: round unit ids, to aim an attack or point a defense.
  def act!(game_player, kind:, ability_id: nil, target_move: nil, warp_to: nil, target_unit: nil, for_unit: nil)
    seat = seat_of(game_player)
    raise BakuganEngine::IllegalMove, "it is not your turn" unless seat == battle.current_seat

    Round.transaction do
      battle.perform(seat, { :kind => kind.to_sym, :card => ability_id, :target_move => target_move,
                             :warp_to => warp_to, :target_unit => target_unit, :for_unit => for_unit })
      save_new_move!(seat)
      sync!
      settle! if battle.finished?
    end
    self
  end

  # For the computer player: it picks an engine option, this saves it.
  def act_option!(game_player, option)
    act!(game_player, kind: option[:kind], ability_id: option[:card]&.id,
                      target_move: option[:target_move], warp_to: option[:warp_to],
                      target_unit: option[:target_unit], for_unit: option[:for_unit])
  end

  # --- saving -----------------------------------------------------------

  # Refresh every cached column from the engine. Safe to call any time.
  # Records the set-up (the Gate Card being set, then each player's first Bakugan being
  # thrown in) as moves numbered ..., -1, 0 so the log reads from the very start. The
  # moves are only a record: the battle is rebuilt from the saved battle moves.
  def log_setup_moves!
    return if round.moves.exists?({ :action_type => Move::SETUP_TYPES })

    entries = [[round.setter, "set_gate", nil]]
    BakuganEngine::SEATS.each { |seat| entries << [game_player_for(seat), "throw_main", unit_for(seat)] }

    first_number = 1 - entries.length
    entries.each_with_index do |(player, type, unit), index|
      Move.create!({ :round => round, :game_player => player, :number => first_number + index,
                     :action_type => type, :round_unit => unit })
    end
  end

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
    add_ons = {}
    gate = if round.gate_snapshot.present?
      BakuganEngine::GateCard.from_h(round.gate_snapshot)
    else
      round.gate_card&.to_engine_gate(setter: seat_of(round.setter))
    end

    BakuganEngine::SEATS.each do |seat|
      unit = unit_for(seat)
      units[seat] = unit.to_engine_unit(seat)
      # Order matters: the hand is drawn from the seed, so the pool must come in a fixed order.
      pools[seat] = pool_for(unit)
      supports[seat] = BakuganEngine::SupportPiece.from_h(unit.support_snapshot) if unit.support_snapshot.present?

      extra = units_for(seat).detect { |u| u.role == "add_on" }
      add_ons[seat] = { :unit => extra.to_engine_unit(seat), :pool => pool_for(extra) } if extra
    end

    battle = BakuganEngine::BattleSetup.build(units: units, pools: pools, gate: gate, seed: seed,
                                              supports: supports, add_ons: add_ons)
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
    moves = round.moves.battle_moves.order(:number).includes(:game_player, :target_move)
    moves.map do |move|
      { :seat => seat_of(move.game_player), :kind => move.action_type.to_sym, :card_id => move.ability_id,
        :target_move => move.target_move&.number, :warp_to => move.warp_to,
        :target_unit => move.target_unit_id, :for_unit => (move.details || {})["for_unit"] }
    end
  end

  def save_new_move!(seat)
    engine_move = battle.moves.last
    target = engine_move.target_move && round.moves.find_by({ :number => engine_move.target_move })
    actor = engine_move.unit_id ? round_unit(engine_move.unit_id) : unit_for(seat)

    move = Move.create!({ :round => round, :game_player => game_player_for(seat),
                          :number => engine_move.number, :action_type => engine_move.type.to_s,
                          :ability_id => engine_move.card&.id, :round_unit => actor,
                          :target_unit_id => engine_move.target_unit_id,
                          :details => engine_move.for_unit_id ? { "for_unit" => engine_move.for_unit_id } : nil,
                          :target_move => target, :warp_to => engine_move.warp_to })

    # The two halves of a transfer share a link: both rows point at the first one's id.
    first_of_link = {}
    engine_move.contributions.each do |c|
      receiver = c.unit_id ? round_unit(c.unit_id) : unit_for(c.seat)
      row = ActiveEffect.create!({ :move => move, :source_unit => actor, :target_unit => receiver,
                                   :resolved_amount => c.amount })
      next unless c.link

      first = first_of_link[c.link]
      if first
        row.update!({ :link_id => first.id })
        first.update!({ :link_id => first.id })
      else
        first_of_link[c.link] = row
      end
    end
  end

  # A move is "voided" when a nullify or Time Warp has cancelled it. That can
  # change back and forth (a nullifier can itself be nullified), so recheck all.
  def sync_voided_moves!
    moves = round.moves.battle_moves.reload.to_a
    ids = moves.to_h { |m| [m.number, m.id] }
    moves.each do |move|
      voider = battle.moves[move.number - 1].voided_by
      wanted = voider && ids[voider]
      move.update!({ :voided_by_id => wanted }) if move.voided_by_id != wanted
    end
  end

  def sync_units!
    defeated = battle.defeated_unit_ids
    BakuganEngine::SEATS.each do |seat|
      combined = battle.combined_unit_ids(seat)
      units_for(seat).each do |unit|
        engine_unit = battle.ledger.unit_by_id(unit.id)
        merged = unit.role == "main" && battle.ledger.piece_active?(seat) ? battle.supports[seat].power : 0
        unit.update!({ :current_g_power => battle.power_of(engine_unit), :piece_g_power => merged,
                       :status => defeated.include?(unit.id) ? "defeated" : "active",
                       :combo_group => combined&.include?(unit.id) ? combined.first : nil })
      end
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
      units_for(seat).each do |unit|
        state = battle.unit_hand_state(battle.ledger.unit_by_id(unit.id))
        # Straight from the table: the unit's association may be cached from an earlier sync.
        RoundAbility.where({ :round_unit_id => unit.id }).delete_all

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
  end

  # The battle just ended: apply Life Gauge loss, capture, and game over. Every
  # defeated unit (or combined group) is its own outcome, so a Trap lost by 500 or
  # more is captured, and ends the game, even if the main Bakugan is untouched.
  def settle!
    result = battle.result
    gauges = BakuganEngine::SEATS.to_h { |seat| [seat, game_player_for(seat).life_gauge] }
    settlement = BakuganEngine::Resolution.settle(battle.outcomes, gauges, capture: round.game.capture_enabled?)

    BakuganEngine::SEATS.each do |seat|
      game_player_for(seat).update!({ :life_gauge => settlement.gauges[seat] })
    end
    round.update!({ :status => "finished", :ended_reason => result.reason.to_s })

    capturing = round.game.capture_enabled? ? battle.outcomes.select { |o| o.margin >= BakuganEngine::CAPTURE_MARGIN } : []
    capturing.each do |outcome|
      winner = game_player_for(BakuganEngine.opponent_of(outcome.loser)).user
      outcome.loser_unit.each do |unit_id|
        round_unit(unit_id).owned_bakugan.captured_by!(winner, game: round.game, margin: outcome.margin)
      end
    end

    return unless settlement.game_over

    winner_user = settlement.winner && game_player_for(settlement.winner).user
    round.game.update!({ :status => "finished", :result => settlement.game_result.to_s, :winner => winner_user })
  end
end
