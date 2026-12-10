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
  ["Phoenix Mirror",  [:defense, :attack], :defense, [[:nullify_ability, {}], [:subtract, { :amount => 80 }]]],
  ["Heat Haze",       [:spell],            :spell,   [[:add, { :amount => 100 }]]],
  ["Smother",         [:spell],            :spell,   [[:nullify_gate, {}]]]
])

tidecrest = Bakugan.find_or_create_by!({ :name => "Tidecrest" }) do |b|
  b.element = "aquos"
  b.base_g_power = 780
  b.description = "A sea serpent that turns an opponent's strength against them."
end

add_abilities(tidecrest, [
  ["Riptide",         [:attack],           :attack,  [[:subtract, { :amount => 120 }]]],
  ["Undertow",        [:attack],           :attack,  [[:transfer, { :amount => 180 }]]],
  ["Maelstrom",       [:attack],           :attack,  [[:subtract, { :amount => 220 }]]],
  ["Coral Wall",      [:defense],          :defense, [[:add, { :amount => 220 }]]],
  ["Tidal Nullify",   [:defense],          :defense, [[:nullify_ability, {}]]],
  ["Mirror Wave",     [:defense, :attack], :defense, [[:nullify_ability, {}], [:subtract, { :amount => 60 }]]],
  ["Deep Current",    [:spell],            :spell,   [[:add, { :amount => 120 }]]],
  ["Drown the Gate",  [:spell],            :spell,   [[:nullify_gate, {}]]]
])

GateCard.find_or_create_by!({ :name => "Fire Field" }) { |g| g.element = "pyrus"; g.bonus_g_power = 100 }
GateCard.find_or_create_by!({ :name => "Tide Field" }) { |g| g.element = "aquos"; g.bonus_g_power = 100 }

puts "Seeded #{Bakugan.count} Bakugan, #{Ability.count} abilities, #{GateCard.count} Gate Cards."
