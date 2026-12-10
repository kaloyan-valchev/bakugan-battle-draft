module ApplicationHelper
  # One line a player can read: what an ability card does.
  def effect_summary(ability)
    ability.effects.map { |effect| effect_text(effect) }.join("; ")
  end

  def effect_text(effect)
    who = effect.target_scope == "all" ? "every unit" : "one unit"
    amount = effect.formula_key.present? ? effect.formula_key.humanize.downcase : effect.amount

    case effect.operation
    when "add" then "adds #{amount} G-Power (#{effect.side == 'opponent' ? 'to the opponent' : 'to you'})"
    when "subtract" then "removes #{amount} G-Power from #{who}"
    when "transfer" then "moves #{amount} G-Power from #{who} to you"
    when "set" then "sets #{who} to #{amount}"
    when "halve_incoming" then "halves attacks aimed at you"
    when "nullify_ability" then "nullifies the opponent's last ability"
    when "nullify_gate" then "nullifies the Gate Card"
    when "time_warp" then "rewinds to a chosen point"
    when "block" then block_text(effect)
    when "revive" then revive_text(effect)
    when "detach" then "detaches #{effect.side == 'self' ? 'your' : "the opponent's"} support piece"
    when "multiply" then multiply_text(effect)
    else effect.operation.humanize.downcase
    end
  end

  # What a Gate Card's effects do, in words: "Alice's units gain 100 G-Power", with whoever it
  # acts for named (the setter, or whoever opens it).
  def gate_effects_text(gate, setter_name, other_name)
    gate.effects.map do |effect|
      opener = (effect.params || {})["for"] == "opener"
      actor = opener ? "whoever opens it" : setter_name
      rival = opener ? "the other player" : other_name
      target = effect.side == "self" ? actor : rival
      amount = effect.formula_key.present? ? effect.formula_key.humanize.downcase : effect.amount

      case effect.operation
      when "add" then "#{target} gains #{amount} G-Power"
      when "subtract" then "#{target} loses #{amount} G-Power"
      when "transfer" then "#{amount} G-Power moves from #{rival} to #{actor}"
      when "set" then "#{target}'s G-Power becomes #{amount}"
      when "halve_incoming" then "attacks aimed at #{target} are halved"
      when "block" then "#{block_text(effect).sub(/\A(you|the opponent)/, target)}"
      when "detach" then "#{target}'s support piece is detached"
      else effect_text(effect)
      end
    end.join("; ")
  end

  def block_text(effect)
    params = effect.params || {}
    what = Array(params["what"]).map { |w| BLOCK_WORDS.fetch(w, w) }.to_sentence
    lasts = params["lasts"] || 1
    span = lasts == "round" ? "for the rest of the round" : "for #{pluralize(lasts, 'action')}"
    condition = params["condition"] ? " while they are #{params['condition'].humanize.downcase}" : ""
    "#{effect.side == 'self' ? 'you' : 'the opponent'} can't use #{what} #{span}#{condition}"
  end

  def revive_text(effect)
    params = effect.params || {}
    if params["what"] == "unit"
      "brings back your last defeated unit#{effect.amount ? " at #{effect.amount} G" : ''}"
    else
      "puts your last used #{params['category'] || 'card'} back in your hand"
    end
  end

  def multiply_text(effect)
    params = effect.params || {}
    factor = params["factor"] || 2
    case params["of"]
    when "own_last" then "multiplies your last ability by #{factor}"
    when "opponent_last"
      params["reflect"] ? "reflects the opponent's last ability back at #{factor}x" : "multiplies the opponent's last ability by #{factor}"
    else "multiplies #{effect.side == 'opponent' ? "the opponent's" : 'your'} G-Power by #{factor}"
    end
  end

  BLOCK_WORDS = { "abilities" => "abilities", "attacks" => "attacks", "defenses" => "defenses", "spells" => "spells",
                  "gate" => "opening the Gate Card", "bring_in" => "bringing in a support piece",
                  "throw" => "throwing in", "combine" => "combining" }.freeze

  # Tells identical Bakugan apart on the roster page: "Emberclaw, copy 2" when you own
  # several, and "captured" for ones you won from someone else.
  def owned_name(owned, all_owned)
    same = all_owned.select { |other| other.bakugan_id == owned.bakugan_id }
    name = owned.bakugan.name
    name += ", copy #{same.index(owned) + 1}" if same.length > 1
    name += ", captured" if owned.original_owner_id != owned.user_id
    name
  end

  def category_text(ability)
    ability.categories.map(&:to_s).join(" + ")
  end
end
