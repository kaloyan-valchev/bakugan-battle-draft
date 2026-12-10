Rails.application.routes.draw do
  devise_for :users

  root({ :to => "games#index" })

  # The rules, in short and in full (open to everyone).
  get("/rules", { :controller => "rules", :action => "basics" })
  get("/rules/full", { :controller => "rules", :action => "full" })

  get("/games", { :controller => "games", :action => "index" })
  post("/games", { :controller => "games", :action => "create" })
  get("/games/:path_id", { :controller => "games", :action => "show" })

  # Tiny JSON check the waiting screens poll, so they only reload when something changed.
  get("/games/:path_id/status", { :controller => "games", :action => "status" })
  get("/rounds/:path_id/status", { :controller => "rounds", :action => "status" })

  # Each player says whether Bakugan may be captured in this game.
  post("/games/:path_id/capture", { :controller => "games", :action => "capture" })

  # Each player secretly picks their roster for the next round.
  get("/games/:path_id/picks/new", { :controller => "picks", :action => "new" })
  post("/games/:path_id/picks", { :controller => "picks", :action => "create" })

  get("/rounds/:path_id", { :controller => "rounds", :action => "show" })
  post("/rounds/:path_id/moves", { :controller => "rounds", :action => "act" })
end
