module BakuganEngine
  # A Trap or second Bakugan waiting to be thrown into the round. Once thrown in
  # (1 action) it is an independent unit with its own G-Power and its own hand.
  AddOn = Struct.new(:unit, :hand, keyword_init: true)
end
