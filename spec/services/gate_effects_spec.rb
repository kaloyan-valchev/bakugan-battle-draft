require "rails_helper"
require "support/game_helpers"

RSpec.describe("Gate Card effects") do
  let(:alice) { make_user("alice") }
  let(:bob) { make_user("bob") }
  let(:game) { Game.start!(player_one: alice, player_two: bob, seed: 11) }
  let(:gp) { game.game_players.index_by(&:user_id) }
  let(:alice_unit) { own(alice, make_bakugan("Drago")) }
  let(:bob_unit) { own(bob, make_bakugan("Preyas")) }
  let(:gate) do
    gate = GateCard.create!({ :name => "Ember Surge", :element => "pyrus", :bonus_g_power => 50 })
    gate.effects.create!({ :operation => "add", :amount => 100 })
    gate
  end

  before do
    [alice, bob].each { |user| OwnedGateCard.create!({ :owner => user, :gate_card => gate }) }
  end

  def start_round
    RoundSession.start!(game: game, setter: game.next_setter, gate_card: gate,
                        units: { gp[alice.id] => alice_unit, gp[bob.id] => bob_unit })
  end

  def open_the_gate(session)
    until session.battle.ledger.gate_state == :open
      seat = session.battle.current_seat
      option = session.battle.options(seat).find { |o| o[:kind] == :open_gate } || { :kind => :skip }
      session.act_option!(session.game_player_for(seat), option)
    end
  end

  it "acts for the player who set it, even when the other player opens it" do
    session = start_round
    setter_seat = session.seat_of(session.round.setter)
    other_seat = BakuganEngine.opponent_of(setter_seat)
    before = session.battle.power(setter_seat)

    seat = session.battle.current_seat
    seat == other_seat ? nil : session.act!(session.game_player_for(seat), kind: "skip")
    session.act!(session.game_player_for(other_seat), kind: "open_gate") if session.battle.current_seat == other_seat

    expect(session.battle.ledger.gate_state).to(eq(:open))
    expect(session.battle.power(setter_seat)).to(eq(before + 150))     # 50 attribute bonus (if it matches) + 100
  end

  it "keeps the gate as it was when the round started, even if the card is edited later" do
    session = start_round
    gate.effects.destroy_all
    gate.update!({ :name => "Renamed" })

    reloaded = RoundSession.load(session.round.reload)
    expect(reloaded.battle.ledger.gate.effects.length).to(eq(1))
    expect(reloaded.battle.ledger.gate.name).to(eq("Ember Surge"))
  end

  it "can be opened and rebuilt from the saved moves" do
    session = start_round
    open_the_gate(session)
    reloaded = RoundSession.load(Round.find(session.round.id))
    expect(reloaded.battle.moves.length).to(eq(session.battle.moves.length))
    expect(reloaded.battle.power(:p1)).to(eq(session.battle.power(:p1)))
    expect(reloaded.battle.power(:p2)).to(eq(session.battle.power(:p2)))
  end

  it "only allows the effects a Gate Card can have" do
    expect(gate.effects.build({ :operation => "nullify_ability" })).not_to(be_valid)
    expect(gate.effects.build({ :operation => "time_warp" })).not_to(be_valid)
    expect(gate.effects.build({ :operation => "block", :side => "self",
                                :params => { "what" => "attacks", "for" => "opener" } })).to(be_valid)
  end

  it "keeps the computer from seeing a closed Gate Card the other player set" do
    session = start_round
    other_seat = BakuganEngine.opponent_of(session.seat_of(session.round.setter))
    view = session.battle.masked_for(other_seat)
    expect(view.ledger.gate.effects).to(be_empty)
    expect(view.ledger.gate.bonus).to(eq(0))
  end

  describe "multiples of 50" do
    it "rejects base G-Powers, bonuses and amounts that aren't" do
      expect(Bakugan.new({ :name => "X", :element => "pyrus", :base_g_power => 775 })).not_to(be_valid)
      expect(Bakugan.new({ :name => "X", :element => "pyrus", :base_g_power => 800 })).to(be_valid)
      expect(SupportPiece.new({ :name => "G", :base_g_power => 80 })).not_to(be_valid)
      expect(GateCard.new({ :name => "G", :bonus_g_power => 75 })).not_to(be_valid)
      expect(gate.effects.build({ :operation => "add", :amount => 120 })).not_to(be_valid)
      expect(gate.effects.build({ :operation => "add", :amount => 150 })).to(be_valid)
    end
  end
end
