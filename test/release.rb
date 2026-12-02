# frozen_string_literal: true

require 'rake'
require 'tmpdir'
load File.expand_path('../rakelib/utils.rake', __dir__)
load File.expand_path('../rakelib/release.rake', __dir__)

def rejects(message)
  yield
rescue RuntimeError => e
  raise unless e.message.include?(message)
else
  raise "Expected rejection: #{message}"
end

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    system('git', 'init', '-q', exception: true)
    system('git', '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
           'commit', '--allow-empty', '-qm', 'Test release', exception: true)
    system('git', 'remote', 'add', 'origin', 'git@github.com:example/SwiftGenPlugin.git', exception: true)
    system('git', 'tag', 'v1.2.3', exception: true)
    File.write('CHANGELOG.md', "## Unreleased\nFuture work\n## 1.2.3\nReleased work\n## 1.2.2\nOlder work\n")

    ENV.update('GITHUB_ACTIONS' => 'true', 'GITHUB_REF_TYPE' => 'tag', 'GITHUB_REF_NAME' => 'v1.2.3',
               'GITHUB_REPOSITORY' => 'example/SwiftGenPlugin')
    remote = Struct.new(:sha).new(`git rev-parse HEAD`.strip)
    releases = []
    client = Object.new
    client.define_singleton_method(:commit) do |repo, ref|
      raise 'Unexpected remote ref' unless [repo, ref] == ['example/SwiftGenPlugin', 'refs/tags/v1.2.3']
      remote
    end
    client.define_singleton_method(:create_release) { |*args| releases << args }
    Utils.define_singleton_method(:octokit_client) { client }

    publish = Rake::Task['release:github']
    publish.execute
    raise 'Wrong release destination, tag or notes' unless releases == [
      ['example/SwiftGenPlugin', 'v1.2.3', { name: 'v1.2.3', body: 'Released work' }]
    ]
    File.write('CHANGELOG.md', "## Unreleased\nFuture work\n")
    publish.execute
    raise 'Expected generated notes' unless releases.last.last == { name: 'v1.2.3', generate_release_notes: true }

    remote.sha = 'different'
    rejects('differs from HEAD') { publish.execute }
    ENV['GITHUB_REPOSITORY'] = 'other/SwiftGenPlugin'
    rejects('origin differs') { publish.execute }
    ENV['GITHUB_REF_TYPE'] = 'branch'
    rejects('Select a version tag') { publish.execute }
    ENV.update('GITHUB_REF_TYPE' => 'tag', 'GITHUB_REF_NAME' => 'Unreleased')
    rejects('Select a version tag') { publish.execute }
    raise 'Invalid ref attempted a release' unless releases.length == 2
  end
end
