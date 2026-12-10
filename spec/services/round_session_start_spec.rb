require "rails_helper"
require "support/game_helpers"

RSpec.describe(RoundSession, ".start!") do
  let(:alice) { make_user("alice") }
  let(:bob) { make_user("bob") }
  let(:game) { Game.start!(player_one: alice, player_two: bob, seed: 9) }
  let(:gp) { game.game_players.index_by(&:user_id) }
  let(:alice_unit) { own(alice, make_bakugan("Drago")) }
  let(:bob_unit) { own(bob, make_bakugan("Preyas")) }
  let(:gate) { GateCard.create!({ :name => "Reactor", :element => "pyrus", :bonus_g_power => 50 }) }

  before do
    [alice, bob].each { |user| OwnedGateCard.create!({ :owner => user, :gate_card => gate }) }
  end

  def start(setter: game.next_setter, gate_card: gate, supports: {}, units: { gp[alice.id] => alice_unit, gp[bob.id] => bob_unit })
    RoundSession.start!(game: game, setter: setter, gate_card: gate_card, units: units, supports: supports)
  end

  it "starts a round for the player whose turn it is to set" do
    setter = game.next_setter
    expect(start(setter: setter).round.setter).to(eq(setter))
  end

  it "logs the Gate Card being set and both Bakugan being thrown in, before move 1" do
    session = start
    setup = session.round.moves.order(:number)
    expect(setup.map(&:action_type)).to(eq(%w[set_gate throw_main throw_main]))
    expect(setup.first.game_player).to(eq(session.round.setter))
    expect(setup.map(&:number)).to(eq([-2, -1, 0]))

    session.act!(session.game_player_for(session.battle.current_seat), kind: "skip")
    expect(session.round.moves.where({ :action_type => "skip" }).first.number).to(eq(1))
    expect(RoundSession.load(session.round).battle.moves.length).to(eq(1))
  end

  it "keeps exactly the engine's hand in the database, however many moves one session makes" do
    session = start
    computer = BakuganEngine::ComputerPlayer.new(rng: Random.new(2))
    6.times do
      break if session.finished?

      seat = session.battle.current_seat
      session.act_option!(session.game_player_for(seat), computer.choose(session.battle, seat))
      BakuganEngine::SEATS.each do |s|
        expect(session.hand_for(session.game_player_for(s)).count).to(eq(session.battle.hand(s).length))
      end
    end
  end

  it "refuses the player who is not due to set the Gate Card" do
    other = game.game_players.where.not({ :id => game.next_setter.id }).first
    expect { start(setter: other) }.to(raise_error(RoundSession::CannotStart, /other player's turn/))
  end

  it "refuses a Gate Card the setter does not own" do
    stray = GateCard.create!({ :name => "Stray", :bonus_g_power => 0 })
    expect { start(gate_card: stray) }.to(raise_error(RoundSession::CannotStart, /doesn't own/))
  end

  it "refuses a Bakugan owned by the other player" do
    units = { gp[alice.id] => bob_unit, gp[bob.id] => alice_unit }
    expect { start(units: units) }.to(raise_error(RoundSession::CannotStart, /isn't owned by/))
  end

  it "refuses a Trap as the main Bakugan" do
    trap = own(alice, make_bakugan("Hylash", kind: "trap"))
    expect { start(units: { gp[alice.id] => trap, gp[bob.id] => bob_unit }) }
      .to(raise_error(RoundSession::CannotStart, /Trap/))
  end

  it "refuses a second round while one is still being played" do
    start
    expect { start }.to(raise_error(RoundSession::CannotStart, /still being played/))
  end

  it "hands the next round to the other player" do
    first = start
    first.round.update!({ :status => "finished" })
    expect(game.reload.next_setter).not_to(eq(first.round.setter))
  end

  describe "with a support piece" do
    let(:alice_bakugan) { alice_unit.bakugan }
    let(:piece) { OwnedSupportPiece.create!({ :owned_bakugan => alice_unit, :support_piece => make_gear(alice_bakugan, power: 150) }) }

    it "refuses a piece attached to a different Bakugan" do
      other = own(alice, make_bakugan("Other"))
      loose = OwnedSupportPiece.create!({ :owned_bakugan => other, :support_piece => make_gear(other.bakugan) })
      expect { start(supports: { gp[alice.id] => loose }) }
        .to(raise_error(RoundSession::CannotStart, /isn't attached/))
    end

    it "keeps the piece out of the totals until it is brought in, then merges it and adds its cards" do
      session = start(supports: { gp[alice.id] => piece })
      unit = session.unit_for(session.seat_of(gp[alice.id]))
      expect(unit.reload.current_g_power).to(eq(800))

      # Play until it is Alice's turn, then bring the piece in.
      alice_seat = session.seat_of(gp[alice.id])
      if session.battle.current_seat != alice_seat
        session.act!(session.game_player_for(session.battle.current_seat), kind: "skip")   # the other side opens with a skip
      end

      session.act!(gp[alice.id], kind: "bring_in")
      expect(unit.reload.piece_g_power).to(eq(150))
      expect(unit.current_g_power).to(eq(950))
      expect(session.hand_for(gp[alice.id]).map { |entry| entry.ability.name }).to(include("Gear Guard"))

      rebuilt = RoundSession.load(session.round.reload)
      expect(rebuilt.battle.power(alice_seat)).to(eq(950))
    end
  end
end

RSpec.describe(RoundSession, "with a Trap") do
  let(:alice) { make_user("alice") }
  let(:bob) { make_user("bob") }
  let(:game) { Game.start!(player_one: alice, player_two: bob, seed: 21) }
  let(:gp) { game.game_players.index_by(&:user_id) }
  let(:gate) { GateCard.create!({ :name => "Reactor", :element => "pyrus", :bonus_g_power => 50 }) }
  let(:alice_main) { own(alice, make_bakugan("Drago", power: 800)) }
  let(:bob_main) { own(bob, make_bakugan("Preyas", power: 700)) }
  let(:alice_trap) { own(alice, make_bakugan("Sparkfly", power: 400, kind: "trap")) }

  before { [alice, bob].each { |user| OwnedGateCard.create!({ :owner => user, :gate_card => gate }) } }

  def begin_round(add_ons: { gp[alice.id] => alice_trap }, supports: {})
    RoundSession.start!(game: game, setter: game.next_setter, gate_card: gate,
                        units: { gp[alice.id] => alice_main, gp[bob.id] => bob_main },
                        add_ons: add_ons, supports: supports)
  end

  it "creates the Trap as an add-on unit that is not in the fight yet" do
    session = begin_round
    seat = session.seat_of(gp[alice.id])
    expect(session.units_for(seat).map(&:role)).to(eq(%w[main add_on]))
    expect(session.battle.units_in_fight(seat).length).to(eq(1))
    expect(session.hand_for(gp[alice.id]).map { |entry| entry.round_unit.role }.uniq).to(eq(%w[main]))
  end

  it "refuses a player who brings both a support piece and a Trap" do
    piece = OwnedSupportPiece.create!({ :owned_bakugan => alice_main, :support_piece => make_gear(alice_main.bakugan) })
    expect { begin_round(supports: { gp[alice.id] => piece }) }
      .to(raise_error(RoundSession::CannotStart, /only one add-on/))
  end

  it "refuses a Trap that belongs to someone else" do
    expect { begin_round(add_ons: { gp[alice.id] => own(bob, make_bakugan("Hylash", kind: "trap")) }) }
      .to(raise_error(RoundSession::CannotStart, /isn't owned/))
  end

  it "plays whole rounds with the computer, saving every move and rebuilding the same result" do
    5.times do |i|
      game = Game.start!(player_one: alice, player_two: bob, seed: 100 + i)
      gp = game.game_players.index_by(&:user_id)
      session = RoundSession.start!(game: game, setter: game.next_setter, gate_card: gate,
                                    units: { gp[alice.id] => alice_main, gp[bob.id] => bob_main },
                                    add_ons: { gp[alice.id] => alice_trap })
      computer = BakuganEngine::ComputerPlayer.new(rng: Random.new(i))
      until session.finished?
        seat = session.battle.current_seat
        session.act_option!(session.game_player_for(seat), computer.choose(session.battle, seat))
      end

      reloaded = RoundSession.load(Round.find(session.round.id))
      expect(reloaded.battle.result.to_h).to(eq(session.battle.result.to_h))
      expect(reloaded.battle.outcomes.map(&:to_a)).to(eq(session.battle.outcomes.map(&:to_a)))
      defeated = session.round.round_players.flat_map(&:round_units).select { |u| u.status == "defeated" }.map(&:id)
      expect(defeated.sort).to(eq(session.battle.defeated_unit_ids.sort))
    end
  end
end
