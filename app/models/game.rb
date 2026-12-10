class Game < ApplicationRecord
  STATUSES = %w[active finished].freeze
  RESULTS = %w[win draw].freeze

  validates(:status, inclusion: { in: STATUSES })
  validates(:result, inclusion: { in: RESULTS }, allow_nil: true)

  belongs_to(:player_one, class_name: "User", foreign_key: "player_one_id")
  belongs_to(:player_two, class_name: "User", foreign_key: "player_two_id")
  belongs_to(:winner, class_name: "User", foreign_key: "winner_id", optional: true)

  has_many(:game_players, class_name: "GamePlayer", foreign_key: "game_id", dependent: :destroy)
  has_many(:rounds, class_name: "Round", foreign_key: "game_id", dependent: :destroy)
  has_many(:captures, class_name: "Capture", foreign_key: "game_id")

  # Creates a game with its two seats. The seed fixes everything random about
  # the game: who sets the first Gate Card, and every hand that gets dealt.
  def self.start!(player_one:, player_two:, seed: rand(1..1_000_000))
    transaction do
      game = create!({ :player_one => player_one, :player_two => player_two, :seed => seed })
      game.game_players.create!({ :user => player_one, :seat => "p1" })
      game.game_players.create!({ :user => player_two, :seat => "p2" })
      game
    end
  end

  # Who sets the Gate Card next. Round 1 is decided by the seed (the "random
  # P1"); after that the setters alternate. A tie therefore hands the next
  # Gate Card to the other player, which is the same rule.
  def next_setter
    last_round = rounds.order(:number).last
    if last_round
      game_players.where.not({ :id => last_round.setter_id }).first
    else
      game_players.order(:seat)[Random.new((seed || 0) + 7919).rand(2)]
    end
  end

  # --- capturing Bakugan: both players have to agree ------------------------------------

  def record_capture_consent!(user, allowed)
    update!({ :capture_consent => capture_consent.merge(user.id.to_s => allowed) })
  end

  def capture_answered_by?(user)
    capture_consent.key?(user.id.to_s)
  end

  # Both players have said yes or no.
  def capture_decided?
    game_players.all? { |gp| capture_consent.key?(gp.user_id.to_s) }
  end

  # Captures happen only if both players agreed. A game nobody was asked about (made
  # without the question) keeps the standard rule: capture on.
  def capture_enabled?
    return true if capture_consent.empty?

    capture_decided? && game_players.all? { |gp| capture_consent[gp.user_id.to_s] == true }
  end

  # Changes whenever something happens that a waiting player's screen should show:
  # a pick, a capture answer, a round starting or ending, the game finishing.
  def change_token
    [rounds.count, rounds.order(:number).last&.status, pending_picks.keys.sort.join(","),
     capture_consent.keys.sort.join(","), status].join("|")
  end

  def current_round
    rounds.find_by({ :status => "active" })
  end

  def game_player_for(user)
    game_players.find_by({ :user_id => user.id })
  end

  def opponent_player_of(user)
    game_players.where.not({ :user_id => user.id }).first
  end

  def includes_user?(user)
    game_players.exists?({ :user_id => user.id })
  end

  def against_computer?
    game_players.joins(:user).exists?({ :users => { :is_computer => true } })
  end
end
