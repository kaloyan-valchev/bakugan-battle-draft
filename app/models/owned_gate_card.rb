class OwnedGateCard < ApplicationRecord
  belongs_to(:owner, class_name: "User", foreign_key: "user_id")
  belongs_to(:gate_card, class_name: "GateCard", foreign_key: "gate_card_id")
end
