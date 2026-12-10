# What a new player owns: a few Bakugan (and a Trap) copied from the catalog, every
# Gate Card, and the support pieces that fit the Bakugan they got.
class StarterCollection
  BAKUGAN = 3
  TRAPS = 1

  def self.grant!(user)
    return if OwnedBakugan.exists?({ :user_id => user.id })

    picks = Bakugan.where({ :kind => "bakugan" }).order(Arel.sql("RANDOM()")).limit(BAKUGAN) +
            Bakugan.where({ :kind => "trap" }).order(Arel.sql("RANDOM()")).limit(TRAPS)

    picks.each do |bakugan|
      owned = OwnedBakugan.create!({ :owner => user, :original_owner => user, :bakugan => bakugan })
      bakugan.support_pieces.each do |piece|
        OwnedSupportPiece.create!({ :owned_bakugan => owned, :support_piece => piece })
      end
    end

    GateCard.find_each { |gate| OwnedGateCard.create!({ :owner => user, :gate_card => gate }) }
  end
end
