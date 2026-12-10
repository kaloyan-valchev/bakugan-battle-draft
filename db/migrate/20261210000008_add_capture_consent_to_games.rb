# Whether each player agrees to Bakugan being captured in this game: { "user id" => true/false }.
# Capture happens only if both say yes.
class AddCaptureConsentToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :capture_consent, :json, null: false, default: {}
  end
end
