class ApplicationController < ActionController::Base
  # Moves change a game, so every form must carry the CSRF token (form_with and
  # button_to add it for you).
  protect_from_forgery({ :with => :exception })

  before_action(:authenticate_user!, { :unless => :devise_controller? })
  before_action :configure_permitted_parameters, if: :devise_controller?

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, :keys => [ :username ])

    devise_parameter_sanitizer.permit(:account_update, :keys => [ :username ])
  end

  private

  # Only the two players of a game may look at it.
  def load_game_for_player(id)
    @game = Game.find_by({ :id => id })
    if @game.nil? || !@game.includes_user?(current_user)
      redirect_to("/", { :alert => "That game isn't yours." })
      return false
    end
    @my_game_player = @game.game_player_for(current_user)
    true
  end
end
