Rails.application.routes.draw do
  devise_for :users

  root({ :to => "games#index" })

  get("/games", { :controller => "games", :action => "index" })
  post("/games", { :controller => "games", :action => "create" })
  get("/games/:path_id", { :controller => "games", :action => "show" })

  # Each player says whether Bakugan may be captured in this game.
  post("/games/:path_id/capture", { :controller => "games", :action => "capture" })

  # Each player secretly picks their roster for the next round.
  get("/games/:path_id/picks/new", { :controller => "picks", :action => "new" })
  post("/games/:path_id/picks", { :controller => "picks", :action => "create" })

  get("/rounds/:path_id", { :controller => "rounds", :action => "show" })
  post("/rounds/:path_id/moves", { :controller => "rounds", :action => "act" })
end
