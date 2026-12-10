# Run every engine test:  ruby engine_tests/run_all.rb
Dir[File.join(__dir__, "*_test.rb")].sort.each { |file| require file }
