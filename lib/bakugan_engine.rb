# The Bakugan rules engine.
#
# This is plain Ruby with no Rails in it, so it can be tested on its own and
# used by both human players and the computer player. The Rails app stores
# games in the database and hands the engine plain objects to work with.
module BakuganEngine
  SEATS = [:p1, :p2].freeze

  ACTIONS_PER_TURN = 2
  MAX_ATTACKS = 3          # per player, per round
  MAX_ABILITIES = 6        # per player, per round
  STARTING_LIFE = 500
  CAPTURE_MARGIN = 500     # a margin this big (or more) ends the game and captures

  # Starting hand: 2 attacks, 2 defenses, 2 spells (a guideline, not a straitjacket).
  HAND_SLOTS = { attack: 2, defense: 2, spell: 2 }.freeze

  # When a slot can't be filled from its own category, try these in order.
  FALLBACKS = {
    attack:  [:attack, :defense, :spell],
    defense: [:defense, :spell, :attack],
    spell:   [:spell, :defense, :attack]
  }.freeze

  class IllegalMove < StandardError; end

  def self.opponent_of(seat)
    seat == :p1 ? :p2 : :p1
  end
end
