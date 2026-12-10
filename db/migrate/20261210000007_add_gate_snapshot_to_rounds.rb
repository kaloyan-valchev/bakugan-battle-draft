# The Gate Card as it was when the round started (saved as plain data, like card_pool),
# so editing the Gate Card later can't change a round already being played.
class AddGateSnapshotToRounds < ActiveRecord::Migration[8.1]
  def change
    add_column :rounds, :gate_snapshot, :json
  end
end
