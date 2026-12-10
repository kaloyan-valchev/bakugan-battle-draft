# Join table: which catalog support pieces fit which catalog Bakugan.
class BakuganSupportPiece < ApplicationRecord
  belongs_to(:bakugan, class_name: "Bakugan", foreign_key: "bakugan_id")
  belongs_to(:support_piece, class_name: "SupportPiece", foreign_key: "support_piece_id")

  validates(:support_piece_id, uniqueness: { scope: :bakugan_id })
end
