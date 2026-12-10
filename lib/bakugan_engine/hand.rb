module BakuganEngine
  # The cards a unit can play right now, plus the reserve it refills from.
  # Every entry remembers which slot it fills (:attack, :defense, :spell), or
  # :extra for fusion abilities, which ride along with their base card and
  # don't use up a slot.
  class Hand
    # via: the number of the revive move that put this card back (nil for a normal card)
    Entry = Struct.new(:card, :slot, :via)

    attr_reader :entries, :reserve

    def initialize(entries:, reserve:, fusions: {})
      @entries = entries
      @reserve = reserve
      @fusions = fusions   # base card id => [fusion cards]
    end

    def cards
      @entries.map(&:card)
    end

    # Cards that arrive mid-battle (a support piece's abilities). They don't use a slot.
    def add_extras(cards)
      cards.each { |card| @entries << Entry.new(card, :extra) }
    end

    # A used card put back in hand by a revive. Any stale copy of it is dropped first.
    def add_revived(card, via)
      @entries.reject! { |e| e.card.id == card.id && e.via }
      @entries << Entry.new(card, :extra, via)
    end

    def size
      @entries.length
    end

    def include?(card)
      @entries.any? { |e| e.card.id == card.id }
    end

    # Play a card: take it out of the hand and refill its slot.
    # Returns the entries that came in.
    def play(card)
      entry = @entries.find { |e| e.card.id == card.id }
      raise ArgumentError, "card is not in this hand" unless entry

      @entries.delete(entry)
      return [] if entry.slot == :extra

      refill(entry.slot)
    end

    # Refill a slot from the reserve: its own category first, then the fallback
    # chain (a defense slot takes a defense, then a spell, then an attack).
    def refill(slot)
      FALLBACKS.fetch(slot).each do |category|
        index = @reserve.index { |c| c.primary == category }
        next unless index

        card = @reserve.delete_at(index)
        added = [Entry.new(card, slot)] + extras_for(card)
        @entries.concat(added)
        return added
      end
      []
    end

    def extras_for(card)
      (@fusions[card.id] || []).map { |fusion| Entry.new(fusion, :extra) }
    end
  end
end
