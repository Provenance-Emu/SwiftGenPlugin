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
      plugin = 'swift package --allow-writing-to-package-directory generate-code-for-resources'
      config = File.join(dir, 'Custom Config.yml')
      Utils.run("#{plugin} config init --no-open --config #{Shellwords.escape(config)}", task, xcrun: true)
      raise 'Test failed, generated configuration is empty or missing' unless File.size?(config)

      File.write(File.join(dir, 'Localizable.strings'), '"greeting" = "Hello";')
      File.write(config, <<~YAML)
        strings:
          inputs: Localizable.strings
          outputs:
            templateName: structured-swift5
            output: Generated.swift
      YAML
      Utils.run("#{plugin} --target SwiftGenPlugin --config #{Shellwords.escape(config)}", task, xcrun: true)
      raise 'Test failed, explicit config did not generate Swift' unless File.size?(File.join(dir, 'Generated.swift'))
    end
  end
end
