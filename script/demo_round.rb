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

game = Game.create!({ :player_one => alice, :player_two => bot, :seed => rand(1..100_000) })
gp_a = GamePlayer.create!({ :game => game, :user => alice, :seat => "p1" })
gp_b = GamePlayer.create!({ :game => game, :user => bot, :seat => "p2" })

session = RoundSession.start!(game: game, setter: gp_a,
                              gate_card: GateCard.find_by!({ :name => "Fire Field" }),
                              units: { gp_a => owned_a, gp_b => owned_b })

puts "Game seed #{game.seed}. #{owned_a.bakugan.name} (setter) vs #{owned_b.bakugan.name}."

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
