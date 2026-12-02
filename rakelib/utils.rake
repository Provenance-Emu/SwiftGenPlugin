# frozen_string_literal: true

# Used constants:
# - MIN_XCODE_VERSION

require 'json'
require 'open3'
require 'pathname'

# Utility functions to run Xcode commands, extract versionning info and logs messages
#
class Utils
  COLUMN_WIDTHS = [45, 12].freeze

  ## [ Run commands ] #########################################################

  # formatter types
  # :xcpretty  : through xcpretty and store in artifacts
  # :raw       : store in artifacts
  # :to_string : run using backticks and return output

  # run a command using xcrun and xcpretty if applicable
  def self.run(command, task, subtask = '', xcrun: false, formatter: :raw)
    commands = if xcrun and OS.mac?
                 Array(command).map { |cmd| "#{version_select} xcrun #{cmd}" }
               else
                 Array(command)
               end
    case formatter
    when :xcpretty then xcpretty(commands, task, subtask)
    when :raw then plain(commands, task, subtask)
    when :to_string then `#{commands.join(' && ')}`
    else raise "Unknown formatter '#{formatter}'"
    end
  end

  ## [ Convenience Helpers ] ##################################################

  def self.swiftgen_version
    File.open('Package.swift').read()
      .match(/https:\/\/.*artifactbundle.zip/)[0]
      .match(/\d+\.\d+\.\d+/)[0]
  end

  def self.podspec_as_json(file)
    file += '.podspec' unless file.include?('.podspec')
    json, _, _ = Open3.capture3('bundle', 'exec', 'pod', 'ipc', 'spec', file)
    JSON.parse(json)
  end

  def self.podspec_version(file)
    podspec_as_json(file)['version']
  end

  def self.pod_trunk_last_version(pod)
    require 'yaml'
    stdout, _, _ = Open3.capture3('bundle', 'exec', 'pod', 'trunk', 'info', pod)
    stdout.sub!("\n#{pod}\n", '')
    last_version_line = YAML.safe_load(stdout).first['Versions'].last
    /^[0-9.]*/.match(last_version_line)[0] # Just the 'x.y.z' part
  end

  def self.spm_own_version(dep)
    dependencies = JSON.load(File.new('Package.resolved'))['object']['pins']
    dependencies.find { |d| d['package'] == dep }['state']['version']
  end  

  def self.spm_resolved_version(dep)
    dependencies = JSON.load(File.new('Package.resolved'))['object']['pins']
    dependencies.find { |d| d['package'] == dep }['state']['version']
  end

  def self.last_git_tag_version
    `git describe --tags --abbrev=0`.strip
  end

  def self.octokit_client
    token   = ENV['GH_TOKEN'] || ENV['DANGER_GITHUB_API_TOKEN']
    token ||= File.exist?('.apitoken') && File.read('.apitoken')
    token ||= File.exist?('../.apitoken') && File.read('../.apitoken')
    Utils.print_error('No .apitoken file found') unless token
    require 'octokit'
    Octokit::Client.new(access_token: token)
  end

  def self.release_tag
    tags, status = Open3.capture2('git', 'tag', '--points-at', 'HEAD')
    raise 'Cannot list tags for the current commit' unless status.success?

    versions = tags.lines.map(&:strip).grep(/\Av?\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?\z/)
    if ENV['GITHUB_ACTIONS'] == 'true'
      ref = ENV.fetch('GITHUB_REF_NAME')
      raise 'Select a version tag pointing at HEAD' unless ENV['GITHUB_REF_TYPE'] == 'tag' && versions.include?(ref)
      return ref
    end
    raise 'Check out a commit with exactly one version tag' unless versions.one?
    versions.first
  end

  def self.release_repository
    remote, status = Open3.capture2('git', 'remote', 'get-url', 'origin')
    match = %r{\A(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)([\w.-]+/[\w.-]+)\z}.match(
      remote.strip.delete_suffix('.git')
    )
    raise 'origin must identify a GitHub repository' unless status.success? && match
    repo = match[1]
    if ENV['GITHUB_ACTIONS'] == 'true' && !repo.casecmp?(ENV.fetch('GITHUB_REPOSITORY'))
      raise 'Checked-out origin differs from the workflow repository'
    end
    repo
  end

  def self.release_notes(tag, changelog_file = 'CHANGELOG.md')
    lines = File.readlines(changelog_file)
    version = tag.delete_prefix('v')
    headings = ["## #{version}", "## v#{version}"]
    start = lines.index { |line| headings.include?(line.strip) }
    return unless start

    lines.drop(start + 1).take_while { |line| !line.start_with?('## ') }.join.strip
  end

  ## [ Print info/errors ] ####################################################

  # print an info header
  def self.print_header(str)
    puts "== #{str.chomp} ==".format(:yellow, :bold)
  end

  # print an info message
  def self.print_info(str)
    puts str.chomp.format(:green)
  end

  # print an error message
  def self.print_error(str)
    puts str.chomp.format(:red)
  end

  # format an info message in a 2 column table
  def self.table_header(col1, col2)
    puts "| #{col1.ljust(COLUMN_WIDTHS[0])} | #{col2.ljust(COLUMN_WIDTHS[1])} |"
    puts "| #{'-' * COLUMN_WIDTHS[0]} | #{'-' * COLUMN_WIDTHS[1]} |"
  end

  # format an info message in a 2 column table
  def self.table_info(label, msg)
    puts "| #{label.ljust(COLUMN_WIDTHS[0])} | 👉  #{msg.ljust(COLUMN_WIDTHS[1] - 4)} |"
  end

  # format a result message in a 2 column table
  def self.table_result(result, label, error_msg)
    if result
      puts "| #{label.ljust(COLUMN_WIDTHS[0])} | #{'✅'.ljust(COLUMN_WIDTHS[1] - 1)} |"
    else
      puts "| #{label.ljust(COLUMN_WIDTHS[0])} | ❌  - #{error_msg.ljust(COLUMN_WIDTHS[1] - 6)} |"
    end
    result
  end

  ## [ Private helper functions ] ##################################################

  # run a command, pipe output through 'xcpretty' and store the output in CI artifacts
  def self.xcpretty(cmd, task, subtask)
    command = Array(cmd).join(' && \\' + "\n")

    if ENV['CI']
      Rake.sh %(set -o pipefail && (\\\n#{command} \\\n) | bundle exec xcpretty --color --report junit)
    elsif system('which xcpretty > /dev/null')
      Rake.sh %(set -o pipefail && (\\\n#{command} \\\n) | bundle exec xcpretty --color)
    else
      Rake.sh command
    end
  end
  private_class_method :xcpretty

  # run a command and store the output in CI artifacts
  def self.plain(cmd, task, subtask)
    command = Array(cmd).join(' && \\' + "\n")

    if ENV['CI']
      if OS.mac?
        Rake.sh %(set -o pipefail && (#{command}))
      else
        # dash on linux doesn't support `set -o`
        Rake.sh %(/bin/bash -eo pipefail -c "#{command}")
      end
    else
      Rake.sh command
    end
  end
  private_class_method :plain

  # select the xcode version we want/support
  def self.version_select
    @version_select ||= compute_developer_dir(MIN_XCODE_VERSION)
  end
  private_class_method :version_select

  # Return the "DEVELOPER_DIR=..." prefix to use in order to point to the best Xcode version
  #
  # @param [String|Float|Gem::Requirement] version_req
  #        The Xcode version requirement.
  #        - If it's a Float, it's converted to a "~> x.y" requirement
  #        - If it's a String, it's converted to a Gem::Requirement as is
  # @note If you pass a String, be sure to use "~> " in the string unless you really want
  #       to point to an exact, very specific version
  #
  def self.compute_developer_dir(version_req)
    version_req = Gem::Requirement.new("~> #{version_req}") if version_req.is_a?(Float)
    version_req = Gem::Requirement.new(version_req) unless version_req.is_a?(Gem::Requirement)
    # if current Xcode already fulfills min version don't force DEVELOPER_DIR=...
    current_xcode_version = `xcodebuild -version`.split("\n").first.match(/[0-9.]+/).to_s
    return '' if version_req.satisfied_by? Gem::Version.new(current_xcode_version)

    supported_versions = all_xcode_versions.select { |app| version_req.satisfied_by?(app[:vers]) }
    latest_supported_xcode = supported_versions.sort_by { |app| app[:vers] }.last

    # Check if it's at least the right version
    if latest_supported_xcode.nil?
      raise "\n[!!!] SwiftGen requires Xcode #{version_req}, but we were not able to find it. " \
        "If it's already installed, either `xcode-select -s` to it, or update your Spotlight index " \
        "with 'mdimport /Applications/Xcode*'\n\n"
    end

    %(DEVELOPER_DIR="#{latest_supported_xcode[:path]}/Contents/Developer")
  end
  private_class_method :compute_developer_dir

  # @return [Array<Hash>] A list of { :vers => ... , :path => ... } hashes
  #                       of all Xcodes found on the machine using Spotlight
  def self.all_xcode_versions
    xcodes = `mdfind "kMDItemCFBundleIdentifier = 'com.apple.dt.Xcode'"`.chomp.split("\n")
    xcodes.map do |path|
      { vers: Gem::Version.new(`mdls -name kMDItemVersion -raw "#{path}"`), path: path }
    end
  end
  private_class_method :all_xcode_versions
end

# OS detection
#
module OS
  def OS.mac?
   (/darwin/ =~ RUBY_PLATFORM) != nil
  end

  def OS.linux?
    OS.unix? and not OS.mac?
  end
end

# Colorization support for Strings
#
class String
  # colorization
  FORMATTING = {
    # text styling
    bold: 1,
    faint: 2,
    italic: 3,
    underline: 4,
    # foreground colors
    black: 30,
    red: 31,
    green: 32,
    yellow: 33,
    blue: 34,
    magenta: 35,
    cyan: 36,
    white: 37,
    # background colors
    bg_black: 40,
    bg_red: 41,
    bg_green: 42,
    bg_yellow: 43,
    bg_blue: 44,
    bg_magenta: 45,
    bg_cyan: 46,
    bg_white: 47
  }.freeze

  # only enable formatting if terminal supports it
  if `tput colors`.chomp.to_i >= 8
    def format(*styles)
      styles.map { |s| "\e[#{FORMATTING[s]}m" }.join + self + "\e[0m"
    end
  else
    def format(*_styles)
      self
    end
  end
end
