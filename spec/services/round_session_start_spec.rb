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
    let(:piece) { OwnedSupportPiece.create!({ :owned_bakugan => alice_unit, :support_piece => make_gear(alice_bakugan, power: 120) }) }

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
      expect(unit.reload.piece_g_power).to(eq(120))
      expect(unit.current_g_power).to(eq(920))
      expect(session.hand_for(gp[alice.id]).map { |entry| entry.ability.name }).to(include("Gear Guard"))

      rebuilt = RoundSession.load(session.round.reload)
      expect(rebuilt.battle.power(alice_seat)).to(eq(920))
    end
  end
end
