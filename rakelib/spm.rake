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
          targets: [.target(name: "Smoke-Feature", path: "Sources", exclude: ["swiftgen.yml"],
                            resources: [.copy("Localizable.strings")],
                            plugins: [.plugin(name: "SwiftGenPlugin", package: "SwiftGenPlugin")])]
        )
      SWIFT
      Dir.mkdir(File.join(dir, 'Sources'))
      File.write(File.join(dir, 'Sources', 'Feature.swift'), "struct Feature {}\n")
      File.write(File.join(dir, 'Sources', 'swiftgen.yml'), '')
      File.write(File.join(dir, 'Sources', 'Localizable.strings'), '"greeting" = "Hello";')
      plugin = "swift package --package-path #{Shellwords.escape(dir)} --allow-writing-to-package-directory " \
               "generate-code-for-resources"
      config = File.join(dir, 'Custom Config.yml')
      Utils.run("#{plugin} config init --no-open --config #{Shellwords.escape(config)}", task, xcrun: true)
      raise 'Test failed, generated configuration is empty or missing' unless File.size?(config)

      File.write(config, <<~YAML)
        strings:
          inputs: Sources/Localizable.strings
          outputs:
            templateName: structured-swift5
            output: ${TARGET_NAME}-${PRODUCT_MODULE_NAME}.swift
      YAML
      output = File.join(dir, 'Smoke-Feature-Smoke_Feature.swift')
      ['', '--verbose'].each do |verbosity|
        Utils.run("#{plugin} --target Smoke-Feature #{verbosity} --config #{Shellwords.escape(config)}", task, xcrun: true)
        raise 'Test failed, selected target or module was missing from the output' unless File.size?(output)
        File.delete(output)
      end

      # Compile both configurations in a single target to catch duplicate output registration.
      { 'SharedStrings' => dir, 'TargetStrings' => File.join(dir, 'Sources') }.each do |name, folder|
        File.write(File.join(folder, 'swiftgen.yml'), <<~YAML)
          strings:
            inputs: ${PROJECT_DIR}/Sources/Localizable.strings
            outputs:
              templateName: structured-swift5
              params:
                enumName: #{name}
              output: ${DERIVED_SOURCES_DIR}/#{name}.swift
        YAML
      end
      File.write(File.join(dir, 'Sources', 'Feature.swift'), <<~SWIFT)
        struct Feature { var greeting: String { SharedStrings.greeting + TargetStrings.greeting } }
      SWIFT
      Utils.run("swift build --package-path #{Shellwords.escape(dir)}", task, xcrun: true)
    end
  end
end
