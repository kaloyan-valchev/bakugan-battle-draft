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

  def start(setter: game.next_setter, gate_card: gate, units: { gp[alice.id] => alice_unit, gp[bob.id] => bob_unit })
    RoundSession.start!(game: game, setter: setter, gate_card: gate_card, units: units)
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
end
