# Each player secretly picks their roster for the next round (main Bakugan, add-on,
# and the Gate Card if they are setting). The round starts when both picks are in.
class AddPendingPicksToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :pending_picks, :json, null: false, default: {}
  end
end
