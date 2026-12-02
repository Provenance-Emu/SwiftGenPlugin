# frozen_string_literal: true

# Used constants:
# _none_

require 'tmpdir'
require 'shellwords'

namespace :spm do
  desc 'Run test command'
  task :test_command do |task|
    Utils.print_header 'Running `generate-code-for-resources` test'
    
    Dir.mktmpdir('.swiftgen-command-', Dir.pwd) do |dir|
      config = File.join(dir, 'swiftgen.yml')
      Utils.run("swift package --allow-writing-to-package-directory generate-code-for-resources " \
                "config init --no-open --config #{Shellwords.escape(config)}", task, xcrun: true)
      raise 'Test failed, generated configuration is empty or missing' unless File.size?(config)
    end
  end
end
