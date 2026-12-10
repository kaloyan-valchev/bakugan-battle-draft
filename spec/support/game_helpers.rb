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

  def own(user, bakugan)
    OwnedBakugan.create!({ :owner => user, :original_owner => user, :bakugan => bakugan })
  end
end

RSpec.configure { |config| config.include(GameHelpers) }
