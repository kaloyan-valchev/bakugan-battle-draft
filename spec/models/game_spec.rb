require "rails_helper"
require "support/game_helpers"

RSpec.describe(Game, type: :model) do
  let(:alice) { make_user("alice") }
  let(:bob) { make_user("bob") }

  it "creates both seats" do
    game = Game.start!(player_one: alice, player_two: bob, seed: 5)
    expect(game.game_players.order(:seat).map(&:seat)).to(eq(%w[p1 p2]))
  end

  it "picks the first setter from the seed, so it is repeatable" do
    first = Game.start!(player_one: alice, player_two: bob, seed: 11).next_setter.seat
    second = Game.start!(player_one: alice, player_two: bob, seed: 11).next_setter.seat
    expect(first).to(eq(second))
  end

  it "does not always pick the same seat" do
    seats = (1..40).map { |seed| Game.start!(player_one: alice, player_two: bob, seed: seed).next_setter.seat }
    expect(seats.uniq.sort).to(eq(%w[p1 p2]))
  end

  it "alternates the setter after each round" do
    game = Game.start!(player_one: alice, player_two: bob, seed: 3)
    first = game.next_setter
    Round.create!({ :game => game, :number => 1, :setter => first, :status => "finished" })
    expect(game.next_setter).to(eq(game.game_players.where.not({ :id => first.id }).first))
  end
end
