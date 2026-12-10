# == Schema Information
#
# Table name: users
#
#  id                     :bigint           not null, primary key
#  email                  :string           default(""), not null
#  encrypted_password     :string           default(""), not null
#  is_computer            :boolean          default(FALSE), not null
#  remember_created_at    :datetime
#  reset_password_sent_at :datetime
#  reset_password_token   :string
#  username               :string
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#
# Indexes
#
#  index_users_on_email                 (email) UNIQUE
#  index_users_on_reset_password_token  (reset_password_token) UNIQUE
#
class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  validates(:username, presence: true, uniqueness: true)

  after_create(:grant_starter_collection)

  # The computer opponent: a normal user the game treats like any other player.
  def self.computer
    user = find_or_create_by!({ :email => "computer@bakugan.local" }) do |u|
      u.username = "Computer"
      u.password = SecureRandom.hex(16)
      u.is_computer = true
    end
    StarterCollection.grant!(user)
    user
  end

  # The computer opponent is just a user with is_computer = true.

  def grant_starter_collection
    StarterCollection.grant!(self)
  end
  private(:grant_starter_collection)

  has_many(:owned_bakugans, class_name: "OwnedBakugan", foreign_key: "user_id")
  has_many(:bakugans, through: :owned_bakugans, source: :bakugan)

  has_many(:owned_gate_cards, class_name: "OwnedGateCard", foreign_key: "user_id")
  has_many(:gate_cards, through: :owned_gate_cards, source: :gate_card)

  has_many(:game_players, class_name: "GamePlayer", foreign_key: "user_id")
  has_many(:games, through: :game_players, source: :game)
end
