# The support piece a unit may bring in, saved as plain data when the round
# starts (like card_pool), so editing the piece later can't change a played round.
class AddSupportSnapshotToRoundUnits < ActiveRecord::Migration[8.1]
  def change
    add_column :round_units, :support_snapshot, :json
  end
end
