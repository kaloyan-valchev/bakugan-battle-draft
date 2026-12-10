# What happens during a game. Created as games are played.
class CreateGamePlay < ActiveRecord::Migration[8.1]
  def change
    create_table :games do |t|
      t.references :player_one, null: false, foreign_key: { to_table: :users }
      t.references :player_two, null: false, foreign_key: { to_table: :users }
      t.references :winner, null: true, foreign_key: { to_table: :users }
      t.string :status, null: false, default: "active"   # active, finished
      t.string :result                                   # win or draw, once finished
      t.bigint :seed                                     # lets a game be replayed exactly

      t.timestamps
    end

    create_table :game_players do |t|
      t.references :game, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :seat, null: false                        # "p1" or "p2"
      t.integer :life_gauge, null: false, default: 500

      t.timestamps
    end
    add_index :game_players, [:game_id, :seat], unique: true

    # One round = one battle.
    create_table :rounds do |t|
      t.references :game, null: false, foreign_key: true
      t.integer :number, null: false
      t.references :setter, null: false, foreign_key: { to_table: :game_players }
      t.references :gate_card, null: true, foreign_key: true
      t.string :status, null: false, default: "active"
      t.string :ended_reason                             # failed_response, skip_skip, caps_exhausted
      # Caches: the move log is the truth, these are rebuilt from it.
      t.boolean :gate_opened, null: false, default: false
      t.boolean :gate_nullified, null: false, default: false

      t.timestamps
    end
    add_index :rounds, [:game_id, :number], unique: true

    create_table :round_players do |t|
      t.references :round, null: false, foreign_key: true
      t.references :game_player, null: false, foreign_key: true
      t.integer :attacks_used, null: false, default: 0   # only ever goes up
      t.integer :abilities_used, null: false, default: 0 # only ever goes up
      t.integer :actions_left, null: false, default: 2

      t.timestamps
    end

    # A unit fighting in a round: a main Bakugan, plus a second Bakugan or a Trap.
    create_table :round_units do |t|
      t.references :round_player, null: false, foreign_key: true
      t.references :owned_bakugan, null: false, foreign_key: true
      t.references :owned_support_piece, null: true, foreign_key: true   # piece brought in, if any
      t.string :role, null: false, default: "main"       # main or add_on
      t.integer :base_g_power, null: false
      t.integer :piece_g_power, null: false, default: 0
      t.integer :current_g_power, null: false            # cache, rebuilt after every move
      t.string :status, null: false, default: "active"   # active or defeated
      t.integer :combo_group                             # units sharing a number are combined

      t.timestamps
    end

    # The hands. This is the only hidden information in the game.
    create_table :round_abilities do |t|
      t.references :round_unit, null: false, foreign_key: true
      t.references :ability, null: false, foreign_key: true
      t.string :state, null: false, default: "reserve"   # reserve, in_hand, played
      t.string :slot_category                            # attack, defense, spell, extra
      t.integer :position                                # order the cards were shuffled into

      t.timestamps
    end

    # The public log. Moves are never deleted; a nullified or rewound move is
    # marked with the move that voided it.
    create_table :moves do |t|
      t.references :round, null: false, foreign_key: true
      t.references :game_player, null: false, foreign_key: true
      t.integer :number, null: false
      t.string :action_type, null: false   # set_gate, throw, ability, bring_in, open_gate, combine, skip
      t.references :ability, null: true, foreign_key: true
      t.references :round_unit, null: true, foreign_key: true
      t.references :target_unit, null: true, foreign_key: { to_table: :round_units }
      t.references :target_move, null: true, foreign_key: { to_table: :moves }
      t.integer :warp_to                                  # for Time Warp
      t.references :voided_by, null: true, foreign_key: { to_table: :moves }
      t.json :details

      t.timestamps
    end
    add_index :moves, [:round_id, :number], unique: true

    # G-Power changes made by a move, with amounts frozen when the card was played.
    # Whether one still counts depends on whether its move has been voided.
    create_table :active_effects do |t|
      t.references :move, null: false, foreign_key: true
      t.references :effect, null: true, foreign_key: true
      t.references :source_unit, null: true, foreign_key: { to_table: :round_units }
      t.references :target_unit, null: false, foreign_key: { to_table: :round_units }
      t.integer :resolved_amount, null: false
      t.integer :link_id                                  # the two halves of a transfer share one

      t.timestamps
    end

    create_table :captures do |t|
      t.references :owned_bakugan, null: false, foreign_key: true
      t.references :from_user, null: false, foreign_key: { to_table: :users }
      t.references :to_user, null: false, foreign_key: { to_table: :users }
      t.references :game, null: false, foreign_key: true
      t.integer :margin, null: false

      t.timestamps
    end
  end
end
