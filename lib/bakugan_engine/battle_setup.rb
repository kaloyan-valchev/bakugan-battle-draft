module BakuganEngine
  # Builds a battle whose hands come from a seed. The same seed and the same
  # recorded moves always rebuild exactly the same battle, so a round can be
  # stored as just (seed + move log) and replayed when it is loaded.
  module BattleSetup
    # pools:   { p1: [Card, ...], p2: [Card, ...] }  (the main unit's full card list)
    # add_ons: { seat => { unit: Unit, pool: [Card, ...] } } a Trap or second Bakugan to throw in
    #          later. A Trap shows all its cards; a second Bakugan is dealt a hand like a main one.
    def self.build(units:, pools:, seed:, gate: nil, first_seat: :p2, actions_left: 1, supports: {}, add_ons: {})
      rng = Random.new(seed)
      hands = { p1: HandBuilder.build(pools.fetch(:p1), rng: rng),
                p2: HandBuilder.build(pools.fetch(:p2), rng: rng) }

      extras = add_ons.transform_values do |spec|
        unit = spec.fetch(:unit)
        hand = unit.kind == :trap ? HandBuilder.everything(spec.fetch(:pool)) : HandBuilder.build(spec.fetch(:pool), rng: rng)
        AddOn.new(unit: unit, hand: hand)
      end

      Battle.new(units: units, hands: hands, gate: gate, first_seat: first_seat,
                 actions_left: actions_left, supports: supports, add_ons: extras)
    end
  end
end
