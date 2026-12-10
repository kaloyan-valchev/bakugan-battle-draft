# The catalog: the card data you write. Nothing in these tables changes during play.
class CreateBakuganCatalog < ActiveRecord::Migration[8.1]
  def change
    # Bakugan and Traps share a table; `kind` tells them apart.
    # Each evolution is its own row, linked back with evolves_from_id.
    # (The column is `element`, not `attribute`: Rails reserves that word.)
    create_table :bakugans do |t|
      t.string :name, null: false
      t.string :kind, null: false, default: "bakugan"   # "bakugan" or "trap"
      t.string :element, null: false                    # pyrus, aquos, ventus, subterra, haos, darkus
      t.integer :base_g_power, null: false
      t.text :description
      t.string :image
      t.references :evolves_from, foreign_key: { to_table: :bakugans }, null: true

      t.timestamps
    end

    create_table :support_pieces do |t|
      t.string :name, null: false
      t.string :kind, null: false, default: "battle_gear"  # "battle_gear" or "mobile_assault"
      t.string :color                                       # gold, silver, bronze (no function yet)
      t.integer :base_g_power, null: false, default: 0
      t.text :description
      t.string :image

      t.timestamps
    end

    # Which catalog Bakugan a support piece fits (many-to-many).
    create_table :bakugan_support_pieces do |t|
      t.references :bakugan, null: false, foreign_key: true
      t.references :support_piece, null: false, foreign_key: true

      t.timestamps
    end
    add_index :bakugan_support_pieces, [:bakugan_id, :support_piece_id], unique: true,
              name: "index_bakugan_pieces_on_bakugan_and_piece"

    create_table :gate_cards do |t|
      t.string :name, null: false
      t.string :element                                   # nil = no attribute bonus
      t.integer :bonus_g_power, null: false, default: 0
      t.text :description

      t.timestamps
    end

    create_table :abilities do |t|
      t.string :name, null: false
      t.text :description

      # Owner: exactly one of these two is set.
      t.references :bakugan, null: true, foreign_key: true
      t.references :support_piece, null: true, foreign_key: true

      # A card can have several roles at once (a reflector is a defense AND an attack).
      t.boolean :is_attack, null: false, default: false
      t.boolean :is_defense, null: false, default: false
      t.boolean :is_spell, null: false, default: false
      t.string :primary_category, null: false             # used when drawing the starting hand

      t.integer :level, null: false, default: 1           # support piece levels
      t.integer :counts_as, null: false, default: 1       # a double ability counts as 2
      t.references :base_ability, null: true, foreign_key: { to_table: :abilities } # fusions point at their base

      t.string :condition_key                             # names a rule in the engine; nil = no condition
      t.text :condition_text                              # what players read
      t.json :condition_params

      t.timestamps
    end
    add_check_constraint :abilities,
                         "(CASE WHEN bakugan_id IS NOT NULL THEN 1 ELSE 0 END) + (CASE WHEN support_piece_id IS NOT NULL THEN 1 ELSE 0 END) = 1",
                         name: "abilities_exactly_one_owner"

    # An ability can unlock for several Gate Cards, and a Gate Card can unlock several abilities.
    create_table :gate_card_unlocks do |t|
      t.references :gate_card, null: false, foreign_key: true
      t.references :ability, null: false, foreign_key: true

      t.timestamps
    end
    add_index :gate_card_unlocks, [:gate_card_id, :ability_id], unique: true

    # Effects are copied per card, never shared. Each belongs to exactly one owner.
    create_table :effects do |t|
      t.references :ability, null: true, foreign_key: true
      t.references :gate_card, null: true, foreign_key: true
      t.references :support_piece, null: true, foreign_key: true   # built-in effects, like Battle Crusher's halving

      t.string :operation, null: false        # add, subtract, transfer, set, halve_incoming, nullify_ability, ...
      t.string :side                          # "self" or "opponent": who it acts on (nil = the usual side for that operation)
      t.string :target_scope, null: false, default: "one" # "one" or "all"
      t.string :target_kind, null: false, default: "any"  # bakugan, trap, support_piece, any
      t.integer :amount                       # fixed amount (nil when a formula is used)
      t.string :formula_key                   # names a formula in the engine, e.g. "to_base_level"
      t.string :duration, null: false, default: "instant" # instant, round, while_attached
      t.boolean :is_live, null: false, default: false
      t.json :params                          # rare extra details, e.g. which attribute a card names

      t.timestamps
    end
    add_check_constraint :effects,
                         "(CASE WHEN ability_id IS NOT NULL THEN 1 ELSE 0 END) + (CASE WHEN gate_card_id IS NOT NULL THEN 1 ELSE 0 END) + (CASE WHEN support_piece_id IS NOT NULL THEN 1 ELSE 0 END) = 1",
                         name: "effects_exactly_one_owner"
  end
end
