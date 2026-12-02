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
      File.write(File.join(dir, 'Package.swift'), <<~SWIFT)
        // swift-tools-version: 6.1
        import PackageDescription
        let package = Package(
          name: "Consumer",
          dependencies: [.package(name: "SwiftGenPlugin", path: "..")],
          targets: [.target(name: "Smoke-Feature", path: "Sources")]
        )
      SWIFT
      Dir.mkdir(File.join(dir, 'Sources'))
      File.write(File.join(dir, 'Sources', 'Feature.swift'), "struct Feature {}\n")
      plugin = "swift package --package-path #{Shellwords.escape(dir)} --allow-writing-to-package-directory " \
               "generate-code-for-resources"
      config = File.join(dir, 'Custom Config.yml')
      Utils.run("#{plugin} config init --no-open --config #{Shellwords.escape(config)}", task, xcrun: true)
      raise 'Test failed, generated configuration is empty or missing' unless File.size?(config)

      File.write(File.join(dir, 'Localizable.strings'), '"greeting" = "Hello";')
      File.write(config, <<~YAML)
        strings:
          inputs: Localizable.strings
          outputs:
            templateName: structured-swift5
            output: ${TARGET_NAME}-${PRODUCT_MODULE_NAME}.swift
      YAML
      Utils.run("#{plugin} --target Smoke-Feature --config #{Shellwords.escape(config)}", task, xcrun: true)
      output = File.join(dir, 'Smoke-Feature-Smoke_Feature.swift')
      raise 'Test failed, selected target or module was missing from the output' unless File.size?(output)
    end
  end
end
