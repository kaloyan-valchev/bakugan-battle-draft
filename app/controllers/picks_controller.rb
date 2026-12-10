class PicksController < ApplicationController
  before_action(:load_game)

  def new
    StarterCollection.grant!(current_user)
    @bakugans = current_user.owned_bakugans.includes({ :bakugan => :support_pieces }, :owned_support_pieces).order(:id)
    @gate_cards = current_user.owned_gate_cards.includes(:gate_card)
    @setting = @my_game_player == @game.next_setter
  end

  def create
    pick = { "main" => params.fetch(:main, "").to_i, "add_on" => params.fetch(:add_on, "none") }
    pick["gate_card"] = params.fetch(:gate_card, "").to_i if @my_game_player == @game.next_setter

    session = RoundDirector.submit_pick!(@game, current_user, pick)
    if session
      redirect_to("/rounds/#{session.round.id}")
    else
      redirect_to("/games/#{@game.id}", { :notice => "Roster locked in. Waiting for #{@game.opponent_player_of(current_user).user.username}." })
    end
  rescue RoundDirector::InvalidPick, RoundSession::CannotStart => error
    redirect_to("/games/#{@game.id}/picks/new", { :alert => error.message })
  end

  private

  def load_game
    return unless load_game_for_player(params.fetch(:path_id))

    if !@game.capture_decided?
      redirect_to("/games/#{@game.id}", { :alert => "Both players have to answer the capture question before picking rosters." })
    elsif @game.status != "active" || @game.current_round
      redirect_to("/games/#{@game.id}", { :alert => "There is no roster to pick right now." })
    elsif RoundDirector.picks_for(@game, current_user).present?
      redirect_to("/games/#{@game.id}", { :notice => "You already picked. Waiting for your opponent." })
    end
  end
end
