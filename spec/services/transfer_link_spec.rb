require "rails_helper"
require "support/game_helpers"

RSpec.describe("Linked transfers") do
  it "gives the two halves of a transfer the same link_id" do
    alice = make_user("alice")
    bob = make_user("bob")
    gate = GateCard.create!({ :name => "G", :element => "pyrus", :bonus_g_power => 50 })
    [alice, bob].each { |user| OwnedGateCard.create!({ :owner => user, :gate_card => gate }) }

    thief = Bakugan.create!({ :name => "Thief", :element => "pyrus", :base_g_power => 800 })
    6.times do |i|
      ability = thief.abilities.new({ :name => "Steal #{i}", :is_attack => true, :primary_category => "attack" })
      ability.effects.build({ :operation => "transfer", :amount => 100 })
      ability.save!
    end

    game = Game.start!(player_one: alice, player_two: bob, seed: 5)
    gp = game.game_players.index_by(&:user_id)
    session = RoundSession.start!(game: game, setter: game.next_setter, gate_card: gate,
                                  units: { gp[alice.id] => own(alice, thief), gp[bob.id] => own(bob, thief) })
    computer = BakuganEngine::ComputerPlayer.new(rng: Random.new(1))
    until session.finished?
      seat = session.battle.current_seat
      session.act_option!(session.game_player_for(seat), computer.choose(session.battle, seat))
    end

    linked = ActiveEffect.where.not({ :link_id => nil }).group_by(&:link_id)
    expect(linked).not_to(be_empty)
    linked.each_value do |halves|
      expect(halves.length).to(eq(2))
      expect(halves.sum(&:resolved_amount)).to(eq(0))
      expect(halves.map(&:move_id).uniq.length).to(eq(1))
    end
    expect(linked.keys).to(all(satisfy { |id| ActiveEffect.exists?({ :id => id }) }))
  end
end
