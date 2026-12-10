# Plays one computer-vs-computer round through the whole stack, to check that
# the engine and the database agree. Run with:
#
#   bin/rails db:seed
#   bin/rails runner script/demo_round.rb

alice = User.find_or_create_by!({ :email => "alice@example.com" }) do |u|
  u.username = "alice"
  u.password = "password123"
end
bot = User.find_or_create_by!({ :email => "bot@example.com" }) do |u|
  u.username = "bot"
  u.password = "password123"
  u.is_computer = true
end

owned_a = OwnedBakugan.create!({ :owner => alice, :original_owner => alice, :bakugan => Bakugan.find_by!({ :name => "Emberclaw" }) })
owned_b = OwnedBakugan.create!({ :owner => bot, :original_owner => bot, :bakugan => Bakugan.find_by!({ :name => "Tidecrest" }) })

[alice, bot].each do |user|
  GateCard.find_each { |gate| OwnedGateCard.find_or_create_by!({ :owner => user, :gate_card => gate }) }
end

piece_a = OwnedSupportPiece.find_or_create_by!({ :owned_bakugan => owned_a, :support_piece => SupportPiece.find_by!({ :name => "Cinder Crusher" }) })
trap_b = OwnedBakugan.create!({ :owner => bot, :original_owner => bot, :bakugan => Bakugan.find_by!({ :name => "Rippler" }) })

game = Game.start!(player_one: alice, player_two: bot)
gp_a = game.game_players.find_by!({ :user => alice })
gp_b = game.game_players.find_by!({ :user => bot })
setter = game.next_setter
gate = GateCard.find_by!({ :name => setter == gp_a ? "Fire Field" : "Tide Field" })

session = RoundSession.start!(game: game, setter: setter, gate_card: gate,
                              units: { gp_a => owned_a, gp_b => owned_b },
                              supports: { gp_a => piece_a },
                              add_ons: { gp_b => trap_b })

puts "Game seed #{game.seed}. #{setter.user.username} sets the Gate Card (#{gate.name}): #{owned_a.bakugan.name} vs #{owned_b.bakugan.name}."

computer = BakuganEngine::ComputerPlayer.new
until session.finished?
  seat = session.battle.current_seat
  player = session.game_player_for(seat)
  session.act_option!(player, computer.choose(session.battle, seat))
end

# Reload from the database alone, to prove the saved moves rebuild the same battle.
reloaded = RoundSession.load(Round.find(session.round.id))

puts
puts "Move log:"
session.round.moves.order(:number).includes(:ability, :game_player).each do |move|
  voided = move.voided? ? "  (voided by ##{move.voided_by.number})" : ""
  puts "  ##{move.number} #{move.game_player.user.email.split('@').first}: #{move.action_type} #{move.ability&.name}#{voided}"
end

result = session.battle.result
puts
puts "Result: #{result.outcome} #{result.winner && "(winner #{result.winner}, margin #{result.margin})"} -- #{result.reason}"
puts "Gauges: " + game.game_players.reload.map { |gp| "#{gp.user.email.split('@').first}=#{gp.life_gauge}" }.join(", ")
puts "Rebuilt from the database: #{reloaded.battle.result.to_h == result.to_h ? 'same result' : 'MISMATCH'}"
