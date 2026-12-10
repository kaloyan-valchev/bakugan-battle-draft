# Sample catalog data, so there is something to play with.
# Run with:  bin/rails db:seed
#
# Each entry is: name, categories, primary category, effects, extra options.
# Effects are [operation, options]. "self" effects act on the card's player.

def add_abilities(bakugan, rows)
  return if bakugan.abilities.any?

  rows.each do |name, categories, primary, effects, extra|
    ability = bakugan.abilities.new({
      :name => name,
      :is_attack => categories.include?(:attack),
      :is_defense => categories.include?(:defense),
      :is_spell => categories.include?(:spell),
      :primary_category => primary.to_s
    }.merge(extra || {}))
    effects.each { |operation, options| ability.effects.build({ :operation => operation.to_s }.merge(options)) }
    ability.save!
  end
end

emberclaw = Bakugan.find_or_create_by!({ :name => "Emberclaw" }) do |b|
  b.element = "pyrus"
  b.base_g_power = 800
  b.description = "A fire drake that burns hottest when cornered."
end

add_abilities(emberclaw, [
  ["Flare Slash",     [:attack],           :attack,  [[:subtract, { :amount => 100 }]]],
  ["Ember Drain",     [:attack],           :attack,  [[:transfer, { :amount => 150 }]]],
  ["Inferno Spike",   [:attack],           :attack,  [[:subtract, { :amount => 200 }]]],
  ["Cinder Guard",    [:defense],          :defense, [[:add, { :amount => 200 }]]],
  ["Ash Veil",        [:defense],          :defense, [[:nullify_ability, {}]]],
  ["Phoenix Mirror",  [:defense, :attack], :defense, [[:nullify_ability, {}], [:subtract, { :amount => 100 }]]],
  ["Heat Haze",       [:spell],            :spell,   [[:add, { :amount => 100 }]]],
  ["Smother",         [:spell],            :spell,   [[:nullify_gate, {}]]]
])

tidecrest = Bakugan.find_or_create_by!({ :name => "Tidecrest" }) do |b|
  b.element = "aquos"
  b.base_g_power = 750
  b.description = "A sea serpent that turns an opponent's strength against them."
end

add_abilities(tidecrest, [
  ["Riptide",         [:attack],           :attack,  [[:subtract, { :amount => 150 }]]],
  ["Undertow",        [:attack],           :attack,  [[:transfer, { :amount => 200 }]]],
  ["Maelstrom",       [:attack],           :attack,  [[:subtract, { :amount => 250 }]]],
  ["Coral Wall",      [:defense],          :defense, [[:add, { :amount => 250 }]]],
  ["Tidal Nullify",   [:defense],          :defense, [[:nullify_ability, {}]]],
  ["Mirror Wave",     [:defense, :attack], :defense, [[:nullify_ability, {}], [:subtract, { :amount => 50 }]]],
  ["Deep Current",    [:spell],            :spell,   [[:add, { :amount => 150 }]]],
  ["Drown the Gate",  [:spell],            :spell,   [[:nullify_gate, {}]]]
])

# A Bakugan built around the open-ended effects. Block, revive, detach and multiply say
# exactly what they do in their params (see BakuganEngine::Effect).
stormwing = Bakugan.find_or_create_by!({ :name => "Stormwing" }) do |b|
  b.element = "ventus"
  b.base_g_power = 750
  b.description = "A hawk that locks the sky around its prey."
end

add_abilities(stormwing, [
  ["Gale Cut",       [:attack],           :attack,  [[:subtract, { :amount => 100 }]]],
  ["Talon Strike",   [:attack],           :attack,  [[:transfer, { :amount => 150 }]]],
  ["Wind Wall",      [:defense],          :defense, [[:add, { :amount => 200 }]]],
  ["Wall Burst",     [:defense],          :defense, [[:multiply, { :params => { "of" => "opponent_last", "factor" => 2, "reflect" => true } }]]],
  ["Gale Lock",      [:spell],            :spell,   [[:block, { :params => { "what" => "attacks", "lasts" => 2 } }]]],
  ["Still Air",      [:spell],            :spell,   [[:block, { :params => { "what" => ["gate", "bring_in", "throw"], "lasts" => "round" } }]]],
  ["Second Wind",    [:spell],            :spell,   [[:revive, { :params => { "what" => "card" } }]]],
  ["Rip Away",       [:spell],            :spell,   [[:detach, {}]]],
  ["Echo Burst",     [:spell],            :spell,   [[:multiply, { :params => { "of" => "own_last", "factor" => 2 } }]]]
])

GateCard.find_or_create_by!({ :name => "Fire Field" }) { |g| g.element = "pyrus"; g.bonus_g_power = 100 }
GateCard.find_or_create_by!({ :name => "Tide Field" }) { |g| g.element = "aquos"; g.bonus_g_power = 100 }

# Gate Cards with effects of their own. They resolve when the card is opened, for the player
# who SET it (whoever opens it), unless an effect says `"for" => "opener"`. Nullifying the Gate
# Card cancels them along with the bonus.
def add_gate(name, element:, bonus:, effects:)
  gate = GateCard.find_or_create_by!({ :name => name }) do |g|
    g.element = element
    g.bonus_g_power = bonus
  end
  return gate if gate.effects.any?

  effects.each { |operation, options| gate.effects.create!({ :operation => operation.to_s }.merge(options)) }
  gate
end

add_gate("Ember Surge", :element => "pyrus", :bonus => 50, :effects => [[:add, { :amount => 100 }]])
add_gate("Riptide Snare", :element => "aquos", :bonus => 50, :effects => [[:subtract, { :amount => 100 }]])
add_gate("Hush Gate", :element => nil, :bonus => 0, :effects => [
  [:block, { :side => "self", :params => { "what" => "attacks", "lasts" => 2, "for" => "opener" } }]
])
add_gate("Iron Veil", :element => "subterra", :bonus => 50, :effects => [[:halve_incoming, {}]])

# Traps fight as independent units, thrown in later for 1 action. They show all of
# their abilities (at least 2), and are usually hybrids.
def add_trap(name, element:, power:, rows:)
  trap = Bakugan.find_or_create_by!({ :name => name }) do |b|
    b.kind = "trap"
    b.element = element
    b.base_g_power = power
  end
  add_abilities(trap, rows)
  trap
end

add_trap("Sparkfly", :element => "pyrus", :power => 400, :rows => [
  ["Spark Reflect", [:defense, :attack], :defense, [[:nullify_ability, {}], [:subtract, { :amount => 50 }]]],
  ["Flicker",       [:attack],           :attack,  [[:transfer, { :amount => 150 }]]]
])

add_trap("Rippler", :element => "aquos", :power => 350, :rows => [
  ["Ripple Guard", [:defense], :defense, [[:add, { :amount => 150 }]]],
  ["Wave Lash",    [:attack],  :attack,  [[:subtract, { :amount => 100 }]]],
  ["Surge Mirror", [:defense, :attack], :defense, [[:nullify_ability, {}], [:subtract, { :amount => 50 }]]]
])

# Support pieces. A piece merges its G-Power when it is brought in (1 action),
# applies its built-in effects, and adds its own abilities. Level 2 abilities
# only work while the Gate Card that unlocks them is open.
def add_piece(bakugan, name, power:, color:, built_in: [], abilities: [], unlocked_by: {})
  piece = SupportPiece.find_or_create_by!({ :name => name }) do |sp|
    sp.kind = "battle_gear"
    sp.color = color
    sp.base_g_power = power
  end
  if piece.built_in_effects.none?
    built_in.each { |operation| piece.built_in_effects.create!({ :operation => operation }) }
  end
  add_abilities(piece, abilities)
  unlocked_by.each do |ability_name, gate_name|
    ability = piece.abilities.find_by!({ :name => ability_name })
    gate = GateCard.find_by!({ :name => gate_name })
    GateCardUnlock.find_or_create_by!({ :ability => ability, :gate_card => gate })
  end
  BakuganSupportPiece.find_or_create_by!({ :bakugan => bakugan, :support_piece => piece })
end

add_piece(emberclaw, "Cinder Crusher", :power => 100, :color => "gold", :built_in => [:halve_incoming],
          :abilities => [
            ["Crusher Smash", [:attack], :attack, [[:subtract, { :amount => 150 }]]],
            ["Crusher Blast", [:attack], :attack, [[:subtract, { :amount => 300 }]], { :level => 2 }]
          ],
          :unlocked_by => { "Crusher Blast" => "Fire Field" })

add_piece(tidecrest, "Tide Runner", :power => 100, :color => "silver",
          :abilities => [["Runner Surge", [:defense], :defense, [[:add, { :amount => 150 }]]]])

puts "Seeded #{Bakugan.count} Bakugan (Traps included), #{Ability.count} abilities, #{GateCard.count} Gate Cards, #{SupportPiece.count} support pieces."
