# A support piece attached to one specific owned Bakugan. It has no owner of
# its own: whoever owns the Bakugan owns the piece.
class OwnedSupportPiece < ApplicationRecord
  belongs_to(:owned_bakugan, class_name: "OwnedBakugan", foreign_key: "owned_bakugan_id")
  belongs_to(:support_piece, class_name: "SupportPiece", foreign_key: "support_piece_id")

  validates(:support_piece_id, uniqueness: { scope: :owned_bakugan_id })
  validate(:piece_fits_this_bakugan)

  has_many(:round_units, class_name: "RoundUnit", foreign_key: "owned_support_piece_id")

  def owner
    owned_bakugan.owner
  end

  private

  def piece_fits_this_bakugan
    return if owned_bakugan.nil? || support_piece.nil?

    unless owned_bakugan.bakugan.support_pieces.exists?({ :id => support_piece_id })
      errors.add(:support_piece, "doesn't fit this Bakugan")
    end
  end
end
