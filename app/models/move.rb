# One entry in the public log. Moves are never deleted. A nullified or
# time-warped move is marked with the move that voided it.
class Move < ApplicationRecord
  ACTION_TYPES = %w[set_gate throw_main throw ability bring_in open_gate combine skip].freeze

  # Set-up moves happen before the battle. They are logged with numbers 0 and below,
  # so the battle's own moves keep numbers 1, 2, 3... exactly as the engine counts them.
  SETUP_TYPES = %w[set_gate throw_main].freeze

  validates(:action_type, inclusion: { in: ACTION_TYPES })
  validates(:number, numericality: { only_integer: true }, uniqueness: { scope: :round_id })

  belongs_to(:round, class_name: "Round", foreign_key: "round_id")
  belongs_to(:game_player, class_name: "GamePlayer", foreign_key: "game_player_id")
  belongs_to(:ability, class_name: "Ability", foreign_key: "ability_id", optional: true)
  belongs_to(:round_unit, class_name: "RoundUnit", foreign_key: "round_unit_id", optional: true)
  belongs_to(:target_unit, class_name: "RoundUnit", foreign_key: "target_unit_id", optional: true)
  belongs_to(:target_move, class_name: "Move", foreign_key: "target_move_id", optional: true)
  belongs_to(:voided_by, class_name: "Move", foreign_key: "voided_by_id", optional: true)

  has_many(:active_effects, class_name: "ActiveEffect", foreign_key: "move_id", dependent: :destroy)

  def self.battle_moves
    where.not({ :action_type => SETUP_TYPES })
  end

  def setup?
    SETUP_TYPES.include?(action_type)
  end

  def voided?
    !voided_by_id.nil?
  end
end
