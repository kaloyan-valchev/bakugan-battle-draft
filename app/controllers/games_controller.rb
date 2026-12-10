class GamesController < ApplicationController
  def index
    @games = current_user.games.includes({ :game_players => :user }).order({ :created_at => :desc })
  end

  def create
    StarterCollection.grant!(current_user)
    typed = params.fetch(:other_username, "").strip
    opponent = if typed.present?
      User.find_by({ :username => typed })
    else
      User.computer
    end

    if opponent.nil? || opponent == current_user
      redirect_to("/games", { :alert => "Pick the computer, or another player's username." })
      return
    end

    StarterCollection.grant!(opponent)
    game = Game.start!(:player_one => current_user, :player_two => opponent)
    game.record_capture_consent!(current_user, params[:capture] == "1")
    game.record_capture_consent!(opponent, true) if opponent.is_computer
    notice = game.capture_decided? ? "Game started. Pick your roster for round 1." : "Game started. #{opponent.username} has to say whether capture is allowed."
    redirect_to("/games/#{game.id}", { :notice => notice })
  end

  def status
    return unless load_game_for_player(params.fetch(:path_id))

    render({ :json => { :token => @game.change_token } })
  end

  # Answers the "may Bakugan be captured in this game?" question, once, before round 1.
  def capture
    return unless load_game_for_player(params.fetch(:path_id))

    if @game.capture_answered_by?(current_user) || @game.rounds.any?
      redirect_to("/games/#{@game.id}", { :alert => "That question is already settled." })
      return
    end

    @game.record_capture_consent!(current_user, params[:allow] == "yes")
    redirect_to("/games/#{@game.id}", { :notice => "Thanks. Capture is #{@game.capture_decided? ? (@game.capture_enabled? ? 'on' : 'off') : 'waiting for the other player'}." })
  end

  def show
    return unless load_game_for_player(params.fetch(:path_id))

    @opponent = @game.opponent_player_of(current_user).user
    @round = @game.current_round
    @finished_rounds = @game.rounds.where({ :status => "finished" }).order({ :number => :desc })
    @setter = @game.next_setter
    @i_picked = RoundDirector.picks_for(@game, current_user).present?
  end
end
