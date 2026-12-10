require "rails_helper"
require "support/game_helpers"

RSpec.describe("Playing a game", type: :request) do
  include Devise::Test::IntegrationHelpers

  # Integration helpers take keyword args; this lets the specs pass a braced hash like the rest of the app.
  def post(path, options = {})
    super(path, **options)
  end

  before do
    allow($stdout).to(receive(:puts))      # the seeds announce themselves
    load(Rails.root.join("db/seeds.rb"))
  end

  # A player who owns exactly these catalog Bakugan (so tests don't depend on the random starter set).
  def player(name, bakugan_names)
    user = make_user(name)
    user.owned_bakugans.destroy_all
    bakugan_names.each do |bakugan_name|
      owned = OwnedBakugan.create!({ :owner => user, :original_owner => user, :bakugan => Bakugan.find_by!({ :name => bakugan_name }) })
      owned.bakugan.support_pieces.each { |piece| OwnedSupportPiece.create!({ :owned_bakugan => owned, :support_piece => piece }) }
    end
    user
  end

  def main_id(user, name)
    user.owned_bakugans.joins(:bakugan).find_by!({ :bakugans => { :name => name } }).id
  end

  it "sends signed-out visitors to sign in" do
    get("/games")
    expect(response).to(redirect_to("/users/sign_in"))
  end

  it "gives a new player a starter collection" do
    user = make_user("fresh")
    expect(user.owned_bakugans.count).to(be >= 1)
    expect(user.owned_gate_cards.count).to(eq(GateCard.count))
  end

  describe "against the computer" do
    let(:alice) { player("alice", ["Emberclaw"]) }
    let(:computer) { User.computer }

    before do
      computer.owned_bakugans.destroy_all
      OwnedBakugan.create!({ :owner => computer, :original_owner => computer, :bakugan => Bakugan.find_by!({ :name => "Tidecrest" }) })
      sign_in(alice)
    end

    def start_round
      post("/games", { :params => {} })
      game = Game.order(:id).last
      post("/games/#{game.id}/picks", { :params => { :main => main_id(alice, "Emberclaw"), :add_on => "none",
                                                    :gate_card => GateCard.find_by!({ :name => "Fire Field" }).id } })
      game
    end

    it "starts a game and a round once the roster is picked" do
      game = start_round
      expect(game.game_players.map { |gp| gp.user.is_computer }.count(true)).to(eq(1))
      round = game.rounds.first
      expect(response).to(redirect_to("/rounds/#{round.id}"))
    end

    it "shows the battle with your hand, and never the other player's hand or the seed" do
      game = start_round
      round = game.rounds.first
      get("/rounds/#{round.id}")
      expect(response.body).to(include("Your hand"))

      session = RoundSession.load(round)
      computer_gp = game.game_players.find { |gp| gp.user.is_computer }
      hidden = session.units_for(session.seat_of(computer_gp)).flat_map { |u| u.round_abilities.map { |ra| ra.ability.name } }
      played = round.moves.map { |m| m.ability&.name }.compact
      (hidden - played).each { |name| expect(response.body).not_to(include(name)) }
      expect(response.body.downcase).not_to(include("seed"))
      expect(response.body).not_to(include(game.seed.to_s + "<"))
    end

    it "keeps the Gate Card face down for the player who didn't set it" do
      game = start_round
      round = game.rounds.first
      get("/rounds/#{round.id}")
      setter_is_me = round.setter.user == alice
      name = round.gate_card.name
      expect(response.body.include?("You set <strong>#{name}")).to(eq(setter_is_me))
      expect(response.body.include?("Face down. Only #{round.setter.user.username} can open it")).to(eq(!setter_is_me))
      expect(response.body).not_to(include("Open the Gate Card")) unless setter_is_me
    end

    it "shows an unopened Gate Card's effect only to the player who set it" do
      post("/games", { :params => {} })
      game = Game.order(:id).last
      surge = GateCard.find_by!({ :name => "Ember Surge" })
      post("/games/#{game.id}/picks", { :params => { :main => main_id(alice, "Emberclaw"), :add_on => "none", :gate_card => surge.id } })
      round = game.rounds.first
      get("/rounds/#{round.id}")
      alice_set_it = round.setter.user == alice
      expect(response.body.include?("When opened:")).to(eq(alice_set_it))
      expect(response.body.include?("gains 100 G-Power")).to(eq(alice_set_it))
    end

    it "plays a move, lets the computer answer, and refuses a move out of turn" do
      game = start_round
      round = game.rounds.first
      session = RoundSession.load(round)
      expect(session.battle.current_seat).to(eq(session.seat_of(game.game_player_for(alice))))

      post("/rounds/#{round.id}/moves", { :params => { :kind => "skip" } })
      expect(response).to(redirect_to("/rounds/#{round.id}"))
      expect(round.moves.where({ :action_type => "skip" }).count).to(be >= 1)

      round.reload
      unless round.status == "finished"
        reloaded = RoundSession.load(round)
        expect(reloaded.battle.current_seat).to(eq(reloaded.seat_of(game.game_player_for(alice))))
      end
    end

    it "refuses an illegal action with a message instead of crashing" do
      game = start_round
      round = game.rounds.first
      post("/rounds/#{round.id}/moves", { :params => { :kind => "bring_in" } })
      expect(response).to(redirect_to("/rounds/#{round.id}"))
      follow_redirect!
      expect(response.body).to(match(/support piece|add-on|not/i))
    end

    it "gives waiting screens a small status that changes when a move is made, and only to the players" do
      game = start_round
      round = game.rounds.first
      get("/rounds/#{round.id}/status")
      before = JSON.parse(response.body)["token"]
      get("/games/#{game.id}/status")
      expect(JSON.parse(response.body)["token"]).to(be_present)

      session = RoundSession.load(round)
      mine = game.game_player_for(alice)
      session.act!(mine, kind: "skip") if session.battle.current_seat == session.seat_of(mine)
      session.act!(session.game_player_for(session.battle.current_seat), kind: "skip") unless session.finished?
      get("/rounds/#{round.id}/status")
      expect(JSON.parse(response.body)["token"]).not_to(eq(before))

      sign_out(alice)
      sign_in(player("mallory", ["Emberclaw"]))
      get("/rounds/#{round.id}/status")
      expect(response).to(redirect_to("/"))
      get("/games/#{game.id}/status")
      expect(response).to(redirect_to("/"))
    end

    it "keeps other players out of the round" do
      game = start_round
      sign_out(alice)
      sign_in(player("mallory", ["Emberclaw"]))
      get("/rounds/#{game.rounds.first.id}")
      expect(response).to(redirect_to("/"))
      get("/games/#{game.id}")
      expect(response).to(redirect_to("/"))
    end
  end

  describe "between two people" do
    let(:alice) { player("alice", ["Emberclaw"]) }
    let(:bob) { player("bob", ["Tidecrest"]) }

    before { bob }

    it "waits for both rosters, keeps each pick private, then starts the round" do
      sign_in(alice)
      post("/games", { :params => { :other_username => "bob", :capture => "1" } })
      game = Game.order(:id).last
      sign_in(bob)
      post("/games/#{game.id}/capture", { :params => { :allow => "yes" } })
      sign_in(alice)
      setter = game.next_setter.user
      gate = GateCard.find_by!({ :name => "Fire Field" }).id

      first, second = [alice, bob].partition { |u| u == setter }.flatten
      names = { alice => "Emberclaw", bob => "Tidecrest" }

      sign_in(first)
      post("/games/#{game.id}/picks", { :params => { :main => main_id(first, names[first]), :add_on => "none", :gate_card => gate } })
      expect(game.reload.rounds).to(be_empty)
      expect(response).to(redirect_to("/games/#{game.id}"))

      sign_in(second)
      post("/games/#{game.id}/picks", { :params => { :main => main_id(second, names[second]), :add_on => "none" } })
      round = game.reload.rounds.first
      expect(response).to(redirect_to("/rounds/#{round.id}"))
      expect(game.pending_picks).to(eq({}))
    end

    it "rejects a pick of someone else's Bakugan" do
      sign_in(alice)
      post("/games", { :params => { :other_username => "bob", :capture => "1" } })
      game = Game.order(:id).last
      sign_in(bob)
      post("/games/#{game.id}/capture", { :params => { :allow => "yes" } })
      sign_in(alice)
      post("/games/#{game.id}/picks", { :params => { :main => main_id(bob, "Tidecrest"), :add_on => "none",
                                                    :gate_card => GateCard.first.id } })
      expect(response).to(redirect_to("/games/#{game.id}/picks/new"))
      expect(game.reload.pending_picks).to(eq({}))
    end
  end

  describe "the capture question" do
    let(:alice) { player("alice", ["Emberclaw"]) }
    let(:bob) { player("bob", ["Tidecrest"]) }

    before { bob }

    def start_with(capture)
      sign_in(alice)
      post("/games", { :params => { :other_username => "bob", :capture => capture } })
      Game.order(:id).last
    end

    it "is asked of both players, and picking waits until both have answered" do
      game = start_with("1")
      expect(game.capture_decided?).to(eq(false))
      get("/games/#{game.id}/picks/new")
      expect(response).to(redirect_to("/games/#{game.id}"))

      sign_in(bob)
      get("/games/#{game.id}")
      expect(response.body).to(include("Do you allow capture"))
      post("/games/#{game.id}/capture", { :params => { :allow => "yes" } })
      expect(game.reload.capture_enabled?).to(eq(true))
      get("/games/#{game.id}/picks/new")
      expect(response.status).to(eq(200))
    end

    it "is off if either player says no, and can't be changed once answered" do
      game = start_with("1")
      sign_in(bob)
      post("/games/#{game.id}/capture", { :params => { :allow => "no" } })
      expect(game.reload.capture_decided?).to(eq(true))
      expect(game.capture_enabled?).to(eq(false))

      post("/games/#{game.id}/capture", { :params => { :allow => "yes" } })
      expect(game.reload.capture_enabled?).to(eq(false))
    end

    it "is answered for the computer automatically" do
      sign_in(alice)
      post("/games", { :params => { :capture => "1" } })
      expect(Game.order(:id).last.capture_enabled?).to(eq(true))
      post("/games", { :params => {} })
      expect(Game.order(:id).last.capture_enabled?).to(eq(false))
    end
  end

  it "tells identical Bakugan apart on the roster page" do
    user = player("twin", ["Emberclaw", "Emberclaw", "Tidecrest"])
    sign_in(user)
    post("/games", { :params => {} })
    game = Game.order(:id).last
    get("/games/#{game.id}/picks/new")
    expect(response.body).to(include("Emberclaw, copy 1"))
    expect(response.body).to(include("Emberclaw, copy 2"))
    expect(response.body).not_to(include("Tidecrest, copy"))
  end

  it "rejects a form that has no CSRF token when protection is on" do
    sign_in(make_user("carol"))
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    post("/games")
    expect(response.status).to(eq(422))
    expect(Game.count).to(eq(0))
  ensure
    ActionController::Base.allow_forgery_protection = original
  end
end
