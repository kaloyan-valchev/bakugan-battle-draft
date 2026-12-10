# The rules of the game, readable without signing in.
class RulesController < ApplicationController
  skip_before_action(:authenticate_user!)

  def basics
  end

  def full
  end
end
