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
    redirect_to("/games/#{game.id}", { :notice => "Game started. Pick your roster for round 1." })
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
