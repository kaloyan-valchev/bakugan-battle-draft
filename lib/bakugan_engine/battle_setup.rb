module BakuganEngine
  # Builds a battle whose hands come from a seed. The same seed and the same
  # recorded moves always rebuild exactly the same battle, so a round can be
  # stored as just (seed + move log) and replayed when it is loaded.
  module BattleSetup
    # pools: { p1: [Card, ...], p2: [Card, ...] }  (the main unit's full card list)
    def self.build(units:, pools:, seed:, gate: nil, first_seat: :p2, actions_left: 1, supports: {})
      rng = Random.new(seed)
      hands = { p1: HandBuilder.build(pools.fetch(:p1), rng: rng),
                p2: HandBuilder.build(pools.fetch(:p2), rng: rng) }

      Battle.new(units: units, hands: hands, gate: gate,
                 first_seat: first_seat, actions_left: actions_left, supports: supports)
    end
  end
end
