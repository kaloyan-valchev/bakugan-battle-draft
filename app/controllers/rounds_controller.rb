class RoundsController < ApplicationController
  before_action(:load_round)

  def show
    @opponent_user = @opponent_gp.user
    @waiting_on_human = !@session.finished? && @session.battle.current_seat != @my_seat && !@opponent_user.is_computer
    @my_turn = !@session.finished? && @session.battle.current_seat == @my_seat
    @moves = @round.moves.order(:number).includes(
      { :ability => :effects }, { :game_player => :user }, { :round_unit => { :owned_bakugan => :bakugan } },
      { :target_unit => { :owned_bakugan => :bakugan } }, :voided_by, :target_move,
      { :active_effects => { :target_unit => { :owned_bakugan => :bakugan } } }
    )
    @my_cards = @session.hand_for(@my_gp).includes({ :round_unit => { :owned_bakugan => :bakugan } }).sort_by { |row| [row.round_unit.role, row.id] }
    @engine_cards = @session.battle.hand(@my_seat).index_by(&:id)
  end

  def act
    kind = params.fetch(:kind)
    unless %w[skip open_gate bring_in throw combine ability].include?(kind)
      redirect_to("/rounds/#{@round.id}", { :alert => "Unknown action." })
      return
    end

    @session.act!(@my_gp,
      :kind => kind,
      :ability_id => integer_or_nil(:ability_id),
      :target_unit => integer_or_nil(:target_unit),
      :for_unit => integer_or_nil(:for_unit),
      :warp_to => integer_or_nil(:warp_to),
      :target_move => integer_or_nil(:target_move))
    RoundDirector.run_computer!(@session)
    redirect_to("/rounds/#{@round.id}")
  rescue BakuganEngine::IllegalMove => error
    redirect_to("/rounds/#{@round.id}", { :alert => error.message })
  end

  def status
    render({ :json => { :token => @round.change_token } })
  end

  private

  def load_round
    @round = Round.find_by({ :id => params.fetch(:path_id) })
    if @round.nil? || !@round.game.includes_user?(current_user)
      redirect_to("/", { :alert => "That round isn't yours." })
      return
    end

    @game = @round.game
    @my_gp = @game.game_player_for(current_user)
    @opponent_gp = @game.opponent_player_of(current_user)
    @session = RoundSession.load(@round)
    @my_seat = @session.seat_of(@my_gp)
    @opp_seat = BakuganEngine.opponent_of(@my_seat)
  end

  def integer_or_nil(key)
    value = params[key]
    value.present? ? value.to_i : nil
  end
end
