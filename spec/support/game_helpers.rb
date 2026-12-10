# Small builders for specs that need a game with two players and a Bakugan each.
module GameHelpers
  def make_user(name)
    User.create!({ :email => "#{name}@example.com", :username => name, :password => "password123" })
  end

  def make_bakugan(name, power: 800, kind: "bakugan")
    bakugan = Bakugan.create!({ :name => name, :element => "pyrus", :base_g_power => power, :kind => kind })
    6.times do |i|
      ability = bakugan.abilities.new({ :name => "#{name} #{i}", :is_attack => true, :primary_category => "attack" })
      ability.effects.build({ :operation => "subtract", :amount => 100 })
      ability.save!
    end
    bakugan
  end

  # A Battle Gear fitted to a Bakugan: it adds power, halves incoming attacks and carries one defense.
  def make_gear(bakugan, power: 100)
    piece = SupportPiece.create!({ :name => "Gear for #{bakugan.name}", :base_g_power => power })
    piece.built_in_effects.create!({ :operation => "halve_incoming" })
    ability = piece.abilities.new({ :name => "Gear Guard", :is_defense => true, :primary_category => "defense" })
    ability.effects.build({ :operation => "add", :amount => 50 })
    ability.save!
    BakuganSupportPiece.create!({ :bakugan => bakugan, :support_piece => piece })
    piece
  end

  def own(user, bakugan)
    OwnedBakugan.create!({ :owner => user, :original_owner => user, :bakugan => bakugan })
  end
end

RSpec.configure { |config| config.include(GameHelpers) }
