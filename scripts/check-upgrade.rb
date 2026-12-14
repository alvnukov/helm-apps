#!/usr/bin/env ruby
# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'psych'
require 'tmpdir'

ROOT = File.expand_path('..', __dir__)
BASELINES = {
  '1.10.1' => '41e21c8ba9443a12e7f775b094bfb71bc340fd59',
  '1.10.2' => '5713ea8b6748dc18fbec122d4385309ddd580af4'
}.freeze
LIB = 'charts/helm-apps'
SCHEMA = 'tests/.helm/values.schema.json'
CASES = [
  ['tests/.helm', 'prod', '1.20.15', '--set', 'global._includes.apps-defaults.enabled=true'],
  ['tests/.helm', 'prod', '1.29.0', '--set', 'global._includes.apps-defaults.enabled=true'],
  ['tests/contracts', 'production', '1.29.0'],
  ['tests/contracts', 'dev', '1.29.0'],
  ['tests/regressions/workloads', 'production', '1.29.0', '-f', File.join(ROOT, 'tests/contracts/values.upgrade-1.10.1.yaml')]
].freeze

# Helm errors can contain rendered Secret values. Never print command output verbatim.
def run(stage, *args)
  out, err, status = Open3.capture3(*args)
  unless status.success?
    code = err[/\[helm-apps:E_\w+\]|Duplicate key|YAML parse error|values don't meet the specifications/]
    app = err[/\bpath=apps-[\w-]+\.[\w-]+/]
    abort ["#{stage} failed (exit #{status.exitstatus})", code, app].compact.join(' ')
  end
  out
end

def package(dir)
  chart = File.join(dir, LIB)
  version = Psych.safe_load(File.read(File.join(chart, 'Chart.yaml'))).fetch('version')
  template = File.join(chart, 'templates/_apps-version.tpl')
  File.write(template, File.read(template).sub('_FLANT_APPS_LIBRARY_VERSION_', version))
  run("Package #{version}", 'helm', 'package', chart, '--destination', dir)
  CASES.map(&:first).uniq.each do |path|
    deps = File.join(dir, path, 'charts')
    FileUtils.mkdir_p(deps)
    FileUtils.cp(File.join(dir, "helm-apps-#{version}.tgz"), deps)
  end
  # Use each package's schema, including on Helm 3.15 which has no --skip-schema-validation.
  FileUtils.cp(File.join(dir, SCHEMA), File.join(dir, 'tests/regressions/workloads/values.schema.json'))
  version
end

def manifests(dir, version, path, env, kube, *args)
  label = "#{version} #{path} #{env} Kubernetes #{kube}"
  label += " #{File.basename(args.last)}" if args.first == '-f'
  yaml = File.join(dir, 'rendered.yaml')
  release = path == 'tests/.helm' ? 'tests' : File.basename(path)
  File.write(yaml, run("Render #{label}", 'helm', 'template', release, File.join(dir, path),
                       '--kube-version', kube, '--set', "global.env=#{env}", *args))
  run("Validate #{label}", 'ruby', File.join(ROOT, 'scripts/validate-yaml-stream.rb'), yaml)
  json = run("Parse #{label}", 'zq', '--input-format', 'yaml', '--doc-mode', 'all', '-c', '.', yaml)
  # A multiset ignores document order but preserves duplicate resources, scalar types and list order.
  result = Hash.new(0)
  json.each_line do |line|
    doc = JSON.parse(line)
    annotations = doc.dig('metadata', 'annotations')
    if annotations && annotations['helm-apps/version'] == version
      annotations['helm-apps/version'] = '<library version>'
    end
    result[doc] += 1
  end
  abort "No resources in #{label}" if result.empty?
  result
rescue JSON::ParserError
  abort "Invalid converted manifest in #{label}"
end

def check_upgrade(tmp, expected, revision)
  old, current, archive = %w[baseline candidate baseline.tar].map { |name| File.join(tmp, name) }
  FileUtils.mkdir_p([old, File.join(current, 'charts')])
  run("Archive #{revision} (requires full git history)", 'git', '-C', ROOT, 'archive', '-o', archive, revision,
      LIB, *CASES.map(&:first).uniq)
  run('Extract baseline', 'tar', '-xf', archive, '-C', old)
  FileUtils.cp_r(File.join(old, 'tests'), current)
  FileUtils.cp_r(File.join(ROOT, LIB), File.join(current, 'charts'))
  FileUtils.cp(File.join(ROOT, SCHEMA), File.join(current, SCHEMA))
  previous, candidate = [old, current].map { |dir| package(dir) }
  abort "Expected #{expected} at #{revision}, found #{previous}" unless previous == expected
  cases = CASES.dup
  if previous == '1.10.2'
    cases << ['tests/regressions/workloads', 'production', '1.29.0', '-f', File.join(old, 'tests/contracts/values.release-images.yaml')]
  end
  failures = 0
  cases.each do |test|
    before = manifests(old, previous, *test)
    after = manifests(current, candidate, *test)
    label = "#{previous} -> #{candidate} #{test.first(3).join(' ')}"
    label += " #{File.basename(test.last)}" if test[3] == '-f'
    if before == after
      puts "PASS #{label} (#{before.values.sum} resources)"
    else
      changed = (before.keys | after.keys).reject { |doc| before[doc] == after[doc] }
      names = changed.map { |doc| [doc['kind'], doc.dig('metadata', 'namespace'), doc.dig('metadata', 'name')].compact.join('/') }
      warn "FAIL #{label}: #{names.uniq.sort.join(', ')}"
      failures += 1
    end
  end
  failures
end

failures = BASELINES.sum do |version, revision|
  Dir.mktmpdir('helm-apps-upgrade-') { |tmp| check_upgrade(tmp, version, revision) }
end
abort "#{failures} upgrade checks failed" unless failures.zero?
