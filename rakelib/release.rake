# frozen_string_literal: true

# Used constants:
# - BUILD_DIR

def first_match_in_file(file, regexp)
  File.foreach(file) do |line|
    m = regexp.match(line)
    return m if m
  end
end

## [ Release a new version ] ##################################################

namespace :release do
  desc 'Create a new release'
  task :new => [:check_versions, :confirm, 'spm:test_command', :github]

  desc 'Check if all versions from the podspecs and CHANGELOG match'
  task :check_versions do
    results = []

    # Check if bundler is installed first, as we'll need it for the cocoapods task (and we prefer to fail early)
    `which bundler`
    results << Utils.table_result(
      $CHILD_STATUS.success?,
      'Bundler installed',
      'Please install bundler using `gem install bundler` and run `bundle install` first.'
    )
    changelog_has_stable = system("grep -qi '^## Stable Branch' CHANGELOG.md")
    results << Utils.table_result(
      !changelog_has_stable,
      'CHANGELOG, No stable',
      'Please remove section for stable branch in CHANGELOG'
    )

    exit 1 unless results.all?
  end

  desc "Ask to release"
  task :confirm do
    print "Release version new version [Y/n]? "
    exit 2 unless STDIN.gets.chomp == 'Y'
  end

  desc "Create a new GitHub release"
  task :github do
    require 'octokit'

    tag = Utils.release_tag
    repo = Utils.release_repository
    notes = Utils.release_notes(tag)
    options = notes.to_s.empty? ? { generate_release_notes: true } : { body: notes }

    client = Utils.octokit_client
    head, status = Open3.capture2('git', 'rev-parse', 'HEAD')
    raise 'Release tag on GitHub differs from HEAD' unless status.success? && client.commit(repo, "refs/tags/#{tag}").sha == head.strip

    puts "Publishing release notes for #{repo} at #{tag}"
    client.create_release(repo, tag, options.merge(name: tag))
  end
end
