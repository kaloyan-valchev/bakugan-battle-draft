require "rails_helper"
require "support/game_helpers"

RSpec.describe("Block, revive, detach and multiply cards") do
  describe Effect do
    let(:ability) { make_bakugan("Test").abilities.first }

    def build(operation, params = {}, **attrs)
      ability.effects.build({ :operation => operation, :params => params }.merge(attrs))
    end

    it "accepts cards that say what they mean, and hands the details to the engine" do
      effect = build("block", { "what" => ["attacks"], "lasts" => 2 }, :target_scope => "all")
      expect(effect).to(be_valid)
      engine = effect.to_engine_effect
      expect(engine.op).to(eq(:block))
      expect(engine.scope).to(eq(:all))
      expect(engine.params).to(eq({ "what" => ["attacks"], "lasts" => 2 }))
      expect(engine.side).to(eq(:opponent))
    end

    it "rejects cards with missing or unknown details" do
      expect(build("block")).not_to(be_valid)
      expect(build("block", { "what" => "everything" })).not_to(be_valid)
      expect(build("revive", { "what" => "soul" })).not_to(be_valid)
      expect(build("multiply", { "of" => "own_last", "reflect" => true })).not_to(be_valid)
      expect(build("detach", { "which" => "bakugan" })).not_to(be_valid)
    end

    it "accepts the other operations too" do
      expect(build("revive", { "what" => "unit" })).to(be_valid)
      expect(build("detach")).to(be_valid)
      expect(build("multiply", { "of" => "power", "factor" => 0.5 }, :side => "opponent")).to(be_valid)
    end
  end

  describe "in a whole round" do
    let(:alice) { make_user("alice") }
    let(:bob) { make_user("bob") }
    let(:gate) { GateCard.create!({ :name => "Reactor", :element => "pyrus", :bonus_g_power => 50 }) }

    def special_bakugan(name)
      bakugan = Bakugan.create!({ :name => name, :element => "ventus", :base_g_power => 800 })
      rows = [
        ["Cut", { :is_attack => true }, "attack", [["subtract", { :amount => 100 }]]],
        ["Siphon", { :is_attack => true }, "attack", [["transfer", { :amount => 120 }]]],
        ["Shield", { :is_defense => true }, "defense", [["add", { :amount => 150 }]]],
        ["Wall Burst", { :is_defense => true }, "defense", [["multiply", { :params => { "of" => "opponent_last", "reflect" => true } }]]],
        ["Lock", { :is_spell => true }, "spell", [["block", { :params => { "what" => "attacks", "lasts" => 2 } }]]],
        ["Again", { :is_spell => true }, "spell", [["revive", { :params => { "what" => "card" } }]]],
        ["Echo", { :is_spell => true }, "spell", [["multiply", { :params => { "of" => "own_last" } }]]]
      ]
      rows.each do |ability_name, flags, primary, effects|
        ability = bakugan.abilities.new({ :name => "#{name} #{ability_name}", :primary_category => primary }.merge(flags))
        effects.each { |operation, options| ability.effects.build({ :operation => operation }.merge(options)) }
        ability.save!
      end
      bakugan
    end

    before do
      [alice, bob].each { |user| OwnedGateCard.create!({ :owner => user, :gate_card => gate }) }
    end

    it "plays through, saves every move and rebuilds the same result" do
      alice_unit = own(alice, special_bakugan("Alpha"))
      bob_unit = own(bob, special_bakugan("Beta"))

      6.times do |i|
        game = Game.start!(player_one: alice, player_two: bob, seed: 300 + i)
        gp = game.game_players.index_by(&:user_id)
        session = RoundSession.start!(game: game, setter: game.next_setter, gate_card: gate,
                                      units: { gp[alice.id] => alice_unit, gp[bob.id] => bob_unit })
        computer = BakuganEngine::ComputerPlayer.new(rng: Random.new(i))
        until session.finished?
          seat = session.battle.current_seat
          session.act_option!(session.game_player_for(seat), computer.choose(session.battle, seat))
        end

        reloaded = RoundSession.load(Round.find(session.round.id))
        expect(reloaded.battle.result.to_h).to(eq(session.battle.result.to_h))
        expect(reloaded.battle.moves.length).to(eq(session.battle.moves.length))
      end
    end
  end
end
