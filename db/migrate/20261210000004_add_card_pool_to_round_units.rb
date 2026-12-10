# The cards (as plain data, in order) a unit started the round with. Rebuilding a
# round reads this list, not the live catalog, so editing a card later can't
# change a round that was already played.
class AddCardPoolToRoundUnits < ActiveRecord::Migration[8.1]
  def change
    add_column :round_units, :card_pool, :json
  end
end
