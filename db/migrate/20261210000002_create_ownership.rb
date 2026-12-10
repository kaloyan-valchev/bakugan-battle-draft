# Who owns what. This persists between games.
# (Assumes the Devise `users` table already exists.)
class CreateOwnership < ActiveRecord::Migration[8.1]
  def change
    # The computer opponent is just a user the engine treats like any other.
    add_column :users, :is_computer, :boolean, null: false, default: false

    # One row per individual Bakugan a player owns. Two players can each own a
    # Drago; each is its own row with its own identity.
    create_table :owned_bakugans do |t|
      t.references :user, null: false, foreign_key: true                    # current owner
      t.references :original_owner, null: false, foreign_key: { to_table: :users }
      t.references :bakugan, null: false, foreign_key: true
      t.string :nickname

      t.timestamps
    end

    # A support piece copy is attached to one specific owned Bakugan, so it
    # changes hands automatically when that Bakugan is captured.
    create_table :owned_support_pieces do |t|
      t.references :owned_bakugan, null: false, foreign_key: true
      t.references :support_piece, null: false, foreign_key: true

      t.timestamps
    end
    add_index :owned_support_pieces, [:owned_bakugan_id, :support_piece_id], unique: true,
              name: "index_owned_pieces_on_owned_bakugan_and_piece"

    create_table :owned_gate_cards do |t|
      t.references :user, null: false, foreign_key: true
      t.references :gate_card, null: false, foreign_key: true

      t.timestamps
    end
  end
end
