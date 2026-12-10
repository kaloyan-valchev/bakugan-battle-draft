module BakuganEngine
  # Builds hands from a unit's full list of cards.
  #
  # The 2 attacks / 2 defenses / 2 spells split is a guideline: when a category
  # runs short, the slot is filled from the next category in FALLBACKS, and a
  # small pool just gives a smaller hand.
  module HandBuilder
    # Starting hand for a main Bakugan (or a second Bakugan).
    #  - conditional cards are held back in the reserve
    #  - a Gate-negating spell is always in the first hand, if there is one
    #  - a fusion ability comes into the hand next to its base card, as an extra
    def self.build(pool, rng: Random.new)
      fusions = pool.select(&:fusion?).group_by(&:fusion_of)
      base = pool.reject(&:fusion?).shuffle(random: rng)
      starters = base.reject(&:conditional?)

      entries = []
      taken = []

      guaranteed = starters.find(&:gate_negate?)
      if guaranteed
        entries << Hand::Entry.new(guaranteed, :spell)
        taken << guaranteed
      end

      # First pass: each slot takes cards of its own category.
      HAND_SLOTS.each do |slot, count|
        need = count - entries.count { |e| e.slot == slot }
        candidates = starters.select { |c| c.primary == slot && !taken.include?(c) }
        candidates.first(need).each do |card|
          entries << Hand::Entry.new(card, slot)
          taken << card
        end
      end

      # Second pass: slots still empty are filled through the fallback chain.
      HAND_SLOTS.each do |slot, count|
        need = count - entries.count { |e| e.slot == slot }
        need.times do
          card = nil
          FALLBACKS.fetch(slot).each do |category|
            card = starters.find { |c| c.primary == category && !taken.include?(c) }
            break if card
          end
          break unless card

          entries << Hand::Entry.new(card, slot)
          taken << card
        end
      end

      extras = entries.flat_map do |entry|
        (fusions[entry.card.id] || []).map { |f| Hand::Entry.new(f, :extra) }
      end

      reserve = base.reject { |c| taken.include?(c) }
      Hand.new(entries: entries + extras, reserve: reserve, fusions: fusions)
    end

    # Traps and support pieces show everything they have, from the start.
    def self.everything(pool)
      fusions = pool.select(&:fusion?).group_by(&:fusion_of)
      base = pool.reject(&:fusion?)

      entries = base.map { |card| Hand::Entry.new(card, card.primary) }
      extras = base.flat_map do |card|
        (fusions[card.id] || []).map { |f| Hand::Entry.new(f, :extra) }
      end

      Hand.new(entries: entries + extras, reserve: [], fusions: fusions)
    end
  end
end
