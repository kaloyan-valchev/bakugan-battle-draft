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
    else effect.operation.humanize.downcase
    end
  end

  def category_text(ability)
    ability.categories.map(&:to_s).join(" + ")
  end
end
