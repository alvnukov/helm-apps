#!/usr/bin/env ruby
# Exercise the source library through its only supported consumer entrypoint.
# Packaging and values are isolated: no dependency builds or tracked mutations.
require 'yaml'
require 'base64'
require 'digest'
require 'tmpdir'
require 'fileutils'
require 'open3'

ROOT = File.expand_path('..', __dir__)
FILTER = ARGV.first

def assert(condition, message)
  raise message unless condition
end

def workload(group = 'apps-stateless', app = {}, container = {})
  { 'global' => { 'env' => 'production' }, group => {
    'review' => { 'enabled' => true, 'containers' => { 'main' => {
      'image' => { 'name' => 'alpine', 'staticTag' => '3' }
    }.merge(container) } }.merge(app)
  } }
end

def object(docs, kind)
  docs.find { |doc| doc['kind'] == kind } || raise("missing #{kind}")
end

def pod(docs, kind = 'Deployment')
  spec = object(docs, kind).fetch('spec')
  spec = spec.fetch('jobTemplate').fetch('spec') if kind == 'CronJob'
  spec.fetch('template').fetch('spec')
end

def render(values)
  File.write(File.join(@chart, 'case.yaml'), YAML.dump(values))
  out, err, status = Open3.capture3('helm', 'template', 'regressions', @chart,
                                  '-f', File.join(@chart, 'case.yaml'), '--kube-version', '1.29.0')
  raise "Helm render failed: #{err.strip}" unless status.success?
  YAML.load_stream(out).compact.select { |doc| doc.is_a?(Hash) && doc['kind'] }
end

tests = {}
%w[Job CronJob].each do |kind|
  tests["#{kind} ServiceAccount"] = proc do
    app = { 'serviceAccount' => { 'enabled' => true, 'name' => { '_default' => 'reviewer' } } }
    app['restartPolicy'] = 'Never'
    app['schedule'] = '*/5 * * * *' if kind == 'CronJob'
    docs = render(workload(kind == 'Job' ? 'apps-jobs' : 'apps-cronjobs', app))
    assert(object(docs, 'ServiceAccount').dig('metadata', 'name') == 'reviewer', 'SA name unresolved')
    assert(pod(docs, kind)['serviceAccountName'] == 'reviewer', 'pod has no serviceAccountName')
  end
end
{ 'env' => { '_default' => 'app: {{ $.CurrentApp.name }}' },
  'tpl' => 'app: {{ $.CurrentApp.name }}' }.each do |mode, selector|
  tests["selector #{mode}"] = proc do
    docs = render(workload('apps-stateless', { 'selector' => selector,
      'podDisruptionBudget' => { 'enabled' => true, 'minAvailable' => 1 } }))
    %w[Deployment PodDisruptionBudget].each do |kind|
      assert(object(docs, kind).dig('spec', 'selector', 'matchLabels') == { 'app' => 'review' }, "#{kind} selector unresolved")
    end
  end
end
tests['external file names'] = proc do
  container = {
    'configFiles' => { 'app.conf' => { 'name' => { '_default' => 'existing-config' }, 'mountPath' => '/app.conf' } },
    'configFilesYAML' => { 'app.yaml' => { 'name' => 'existing-{{ $.CurrentApp.name }}', 'mountPath' => '/app.yaml' } },
    'secretConfigFiles' => { 'secret.conf' => { 'name' => { '_default' => 'existing-secret-{{ $.CurrentApp.name }}' }, 'mountPath' => '/secret.conf' } }
  }
  docs = render(workload('apps-stateless', {}, container))
  names = pod(docs).fetch('volumes').map { |v| v.dig('configMap', 'name') || v.dig('secret', 'secretName') }
  assert(names.sort == %w[existing-config existing-review existing-secret-review].sort, "external names unresolved: #{names}")
  assert(docs.none? { |d| %w[ConfigMap Secret].include?(d['kind']) }, 'external files created managed objects')
end
tests['managed file names'] = proc do
  file = { 'content' => 'managed-content', 'name' => '{{ fail "managed name must be ignored" }}', 'mountPath' => '/app.conf' }
  yaml_file = file.merge('content' => { 'keep' => { '_default' => 'value' } }, 'mountPath' => '/app.yaml')
  docs = render(workload('apps-stateless', {}, { 'configFiles' => { 'app.conf' => file },
    'configFilesYAML' => { 'app.yaml' => yaml_file }, 'secretConfigFiles' => { 'secret.conf' => file } }))
  references = pod(docs).fetch('volumes').map { |v| v.dig('configMap', 'name') || v.dig('secret', 'secretName') }
  names = docs.select { |doc| %w[ConfigMap Secret].include?(doc['kind']) }.map { |doc| doc.dig('metadata', 'name') }
  assert(references.sort == names.sort, 'managed volume names do not match created objects')
end
tests['container volumes'] = proc do
  init = { 'image' => { 'name' => 'alpine', 'staticTag' => '3' }, 'volumes' => "- name: init-data\n  emptyDir: {}\n" }
  docs = render(workload('apps-stateless', {
    'volumes' => "- name: app-data\n  emptyDir: {}\n", 'initContainers' => { 'prepare' => init,
      'disabled' => init.merge('enabled' => false, 'volumes' => "- name: disabled\n  emptyDir: {}\n") }
  }, { 'volumes' => { '_default' => "- name: {{ $.CurrentApp.name }}-data\n  emptyDir: {}\n" },
       'volumeMounts' => "- name: review-data\n  mountPath: /data\n" }))
  names = pod(docs).fetch('volumes').map { |v| v.fetch('name') }
  assert(names.sort == %w[app-data init-data review-data].sort, "missing container volumes: #{names}")
end
tests['volume standalone empty lists and literal argv'] = proc do
  app = { 'service' => { 'name' => 'review' }, 'volumeClaimTemplates' => '[]', 'volumes' => '[]' }
  argument = 'error converting YAML to JSON: invalid input'
  docs = render(workload('apps-stateful', app, { 'args' => "- \"#{argument}\"\n" }))
  assert(object(docs, 'StatefulSet').dig('spec', 'volumeClaimTemplates') == [], 'empty claim list omitted')
  spec = pod(docs, 'StatefulSet')
  assert(spec['volumes'] == [], 'explicit empty pod volume list omitted')
  assert(spec.dig('containers', 0, 'args') == [argument], 'literal argument mistaken for a parser error')
end
tests['volume legacy class selection and external service'] = proc do
  app = { 'service' => { 'enabled' => false }, 'extraSpec' => 'serviceName: existing' }
  claim = { 'mountPath' => '/data', 'storageClass' => '', 'size' => '1Gi' }
  values = workload('apps-stateful', app, { 'persistantVolumes' => { 'data' => claim } })
  spec = object(render(values), 'StatefulSet').fetch('spec')
  assert(spec['serviceName'] == 'existing', 'lost external service')
  assert(spec.dig('volumeClaimTemplates', 0, 'spec', 'storageClassName').nil?, 'changed default storage class')
  claim['storageClass'] = '{{ "fast" | quote }}'
  claim['accessModes'] = ['ReadOnlyMany']
  values['global']['validation'] = { 'allowNativeListsInBuiltInListFields' => true }
  spec = object(render(values), 'StatefulSet').dig('spec', 'volumeClaimTemplates', 0, 'spec')
  assert(spec['storageClassName'] == 'fast' && spec['accessModes'] == ['ReadWriteOnce'], 'changed immutable claim')
end
tests['volume claims and mounts from mixed sources'] = proc do
  app = {
    'useVolumeClaimTemplatesV2' => true,
    'service' => { 'name' => 'review' },
    'volumeClaimTemplates' => '[{metadata: {name: data}, spec: {accessModes: [ReadWriteOnce], resources: {requests: {storage: 1Gi}}}}]'
  }
  container = {
    'volumeMounts' => '[{name: data, mountPath: /data, readOnly: true}]',
    'persistantVolumes' => {
      'logs' => { 'mountPath' => { '_default' => '/dev', 'production' => '/{{ $.CurrentContainer.name }}/logs' },
                  'size' => '2Gi', 'storageClass' => '', 'accessModes' => '[ReadWriteMany]' },
      'temp' => { 'mountPath' => '/{{ randAlpha 8 | lower }}', 'size' => '3Gi', 'storageClass' => 'fast' }
    }
  }
  docs = render(workload('apps-stateful', app, container))
  claims = object(docs, 'StatefulSet').dig('spec', 'volumeClaimTemplates')
  mounts = pod(docs, 'StatefulSet').dig('containers', 0, 'volumeMounts')
  assert(mounts.size == 3 && mounts[0]['readOnly'] == true, 'manual mount lost or changed type')
  assert(mounts[1]['mountPath'] == '/main/logs', 'mount path did not resolve env and container scope')
  assert(mounts[2]['mountPath'].match?(%r{\A/[a-z]{8}\z}), 'mount path template not rendered')
  names = ['data', 'logs-containers-review-main--main-logs', "temp-containers-review-main--#{mounts[2]['mountPath'][1..-1]}"]
  assert(claims.map { |v| v.dig('metadata', 'name') } == names, 'claim names differ from resolved paths')
  assert(mounts.map { |v| v['name'] } == names, 'claim and mount names differ')
  assert(claims[1].dig('spec', 'storageClassName') == '', 'empty storage class became null')
  assert(claims[1].dig('spec', 'accessModes') == ['ReadWriteMany'], 'flow access modes lost')
  assert(claims[2].dig('spec', 'accessModes') == ['ReadWriteOnce'], 'default access mode changed')
end
tests['volume native access modes and empty lists'] = proc do
  volume = { 'mountPath' => '/data', 'size' => '1Gi', 'storageClass' => 'fast',
             'accessModes' => { '_default' => ['ReadWriteOnce'], 'production' => ['ReadOnlyMany'] } }
  values = workload('apps-stateful', { 'useVolumeClaimTemplatesV2' => true, 'service' => { 'name' => 'review' }, 'volumeClaimTemplates' => '[]' },
                    { 'volumeMounts' => '[]', 'persistantVolumes' => { 'data' => volume } })
  begin
    render(values)
    raise 'native access modes accepted without opt-in'
  rescue RuntimeError => e
    assert(e.message.include?('E_UNEXPECTED_LIST'), "expected native list error: #{e.message}")
  end
  values['global']['validation'] = { 'allowNativeListsInBuiltInListFields' => true }
  docs = render(values)
  claims = object(docs, 'StatefulSet').dig('spec', 'volumeClaimTemplates')
  assert(claims.size == 1 && claims[0].dig('spec', 'accessModes') == ['ReadOnlyMany'], 'native access modes ignored')
  assert(pod(docs, 'StatefulSet').dig('containers', 0, 'volumeMounts') ==
         [{ 'name' => 'data-containers-review-main--data', 'mountPath' => '/data' }], 'literal path changed')
end
tests['volume and environment flow lists with generated entries'] = proc do
  container = {
    'volumes' => '[{name: cache, emptyDir: {}}]',
    'volumeMounts' => '[{name: cache, mountPath: /cache}]',
    'configFiles' => { 'app.conf' => { 'name' => 'runtime', 'mountPath' => '/app.conf' } },
    'envVars' => { 'LOG_LEVEL' => 'info' }, 'env' => '[{name: PORT, value: "080"}]',
    'sharedEnvConfigMaps' => ['shared'], 'envFrom' => '[{secretRef: {name: manual}}]'
  }
  spec = pod(render(workload('apps-stateless', { 'volumes' => '[]' }, container)))
  main = spec.fetch('containers').first
  names = spec.fetch('volumes').map { |v| v['name'] }
  assert(names.size == 2 && names.first == 'cache', 'manual or generated volume lost')
  assert(main.fetch('volumeMounts').map { |v| v['name'] } == names, 'merged volume mounts do not match volumes')
  assert(main.fetch('env').map { |entry| entry['value'] } == %w[info 080], 'environment order or value type changed')
  assert(main.fetch('envFrom') == [{ 'configMapRef' => { 'name' => 'shared' } },
                                   { 'secretRef' => { 'name' => 'manual' } }], 'envFrom order changed')
end
tests['volume storage class selection'] = proc do
  volumes = {}
  [nil, { 'dev' => 'slow' }, { '_default' => 'fast', 'production' => nil },
   { '_default' => 'fast', 'production' => '' }, { '_default' => '{{ $.CurrentApp.name }}-fast' }].each_with_index do |value, i|
    volumes["data-#{i}"] = { 'mountPath' => "/data-#{i}", 'size' => '1Gi', 'storageClass' => value }
  end
  docs = render(workload('apps-stateful', { 'useVolumeClaimTemplatesV2' => true, 'service' => { 'name' => 'review' } }, { 'persistantVolumes' => volumes }))
  classes = object(docs, 'StatefulSet').dig('spec', 'volumeClaimTemplates').map { |v| v.dig('spec', 'storageClassName') }
  assert(classes == [nil, nil, nil, '', 'review-fast'], "storage class handling changed: #{classes.inspect}")
end
tests['duplicate volumes'] = proc do
  begin
    render(workload('apps-stateless', { 'volumes' => "- name: data\n  emptyDir: {}\n" },
      { 'volumes' => "- name: data\n  emptyDir: {}\n" }))
  rescue => e
    assert(e.message.include?('E_VOLUME_NAME_CONFLICT'), "wrong duplicate volume error: #{e.message}")
    next
  end
  raise 'duplicate pod volumes accepted'
end
tests['container volume template context'] = proc do
  container = { 'image' => { 'name' => 'alpine', 'staticTag' => '3' },
    'volumes' => "- name: {{ $.CurrentContainer.name }}-data\n  emptyDir: {}\n",
    'volumeMounts' => "- name: {{ $.CurrentContainer.name }}-data\n  mountPath: /data\n" }
  values = workload('apps-stateless', { 'initContainers' => { 'prepare' => Marshal.load(Marshal.dump(container)) },
    'containers' => { 'first' => Marshal.load(Marshal.dump(container)), 'second' => Marshal.load(Marshal.dump(container)) } })
  spec = pod(render(values))
  names = spec.fetch('volumes').map { |volume| volume.fetch('name') }
  assert(names.sort == %w[first-data prepare-data second-data], "container context lost: #{names}")
  (spec.fetch('containers') + spec.fetch('initContainers')).each do |entry|
    assert(entry.fetch('volumeMounts').first.fetch('name') == "#{entry.fetch('name')}-data", 'volume/mount contexts differ')
  end
end
tests['alwaysRestart'] = proc do
  docs = render(workload('apps-stateless', { 'alwaysRestart' => true }))
  env = pod(docs).fetch('containers').first.fetch('env')
  assert(env.any? { |v| v['name'] == 'FL_APP_ALWAYS_RESTART' && v['value'].size == 20 }, 'restart env absent')
end
tests['envYAML scalar override'] = proc do
  docs = render(workload('apps-stateless', {}, { 'envVars' => { 'FOO' => 'local' },
    'envYAML' => { 'foo' => { '_default' => 'base' }, 'bar' => { '_default' => 'fallback' } } }))
  env = pod(docs).fetch('containers').first.fetch('env').to_h { |v| [v['name'], v['value']] }
  assert(env['FOO'] == 'local' && env['BAR'] == 'fallback', "wrong scalar override: #{env}")
end
tests['envYAML map override'] = proc do
  docs = render(workload('apps-stateless', {}, { 'envVars' => { 'FOO' => { 'production' => 'local' } },
    'envYAML' => { 'foo' => { '_default' => 'base', 'production' => 'base-production' } } }))
  assert(pod(docs).fetch('containers').first.fetch('env').any? { |v| v['name'] == 'FOO' && v['value'] == 'local' }, 'env-map override lost')
end
tests['nested config cleanup'] = proc do
  docs = render(workload('apps-stateless', {}, { 'configFilesYAML' => { 'app.yaml' => {
    'mountPath' => '/app.yaml', 'content' => { 'keep' => { '_default' => 'value' },
      'section' => { '_default' => { 'empty' => {} } } }
  } } }))
  data = YAML.safe_load(object(docs, 'ConfigMap').dig('data', 'app.yaml'))
  assert(data == { 'keep' => 'value' }, "empty nested content survived cleanup: #{data}")
end
tests['Secret data files named after an environment'] = proc do
  files = { 'production' => 'payload', 'file.txt' => 'body' }
  values = { 'apps-secrets' => { 'runtime' => { 'enabled' => true, 'data' => files, 'envVars' => { 'MODE' => 'fast' } } } }
  data = object(render(values), 'Secret').fetch('data')
  assert(data == { 'production' => 'cGF5bG9hZA==', 'file.txt' => 'Ym9keQ==', 'MODE' => 'ZmFzdA==' }, 'Secret lost a file or env var')
  files['production'] = 'key: plain-text'
  data = object(render(values), 'Secret').fetch('data')
  assert(data['file.txt'] == 'Ym9keQ==' && data['production'] == Base64.strict_encode64(files['production']), 'YAML file mistaken for an env map')
  files.delete('production')
  files['file.txt'] = 'key: Ym9keQ=='
  assert(object(render(values), 'Secret').dig('data', 'file.txt') == Base64.strict_encode64(files['file.txt']), 'YAML file was discarded')
end
tests['Secret data preserves legacy raw precedence'] = proc do
  secret = { 'enabled' => true, 'envVars' => { 'MODE' => 'old', 'UNUSED' => '{{ fail "inactive envVars" }}' } }
  values = { 'apps-secrets' => { 'runtime' => secret } }
  raw = "MODE: Ym9keQ==\n"
  [raw, { '_default' => raw }, { 'production' => raw, 'dev' => '{{ fail "inactive branch" }}' }].each do |data|
    secret['data'] = data
    assert(object(render(values), 'Secret')['data'] == { 'MODE' => 'Ym9keQ==' }, 'legacy raw data did not win')
  end
  secret['mergeEnvVarsIntoData'] = false
  secret['data'] = '{}'
  assert(object(render(values), 'Secret')['data'] == {}, 'empty raw map was rewritten')
  secret['data'] = { 'production' => 'KEY: YR==' }
  assert(object(render(values), 'Secret')['data'] == { 'KEY' => 'YR==' }, 'raw base64 padding was normalized')
end
tests['Secret data preserves file precedence'] = proc do
  secret = { 'enabled' => true, 'envVars' => { 'MODE' => 'old', 'TOKEN' => 'abc' }, 'data' => { 'MODE' => 'body' } }
  data = object(render('apps-secrets' => { 'runtime' => secret }), 'Secret')['data']
  assert(data == { 'MODE' => 'Ym9keQ==', 'TOKEN' => 'YWJj' }, 'file data no longer wins over envVars')
end
tests['Secret data raw and environment-specific blocks'] = proc do
  secret = { 'enabled' => true, 'mergeEnvVarsIntoData' => true, 'envVars' => { 'MODE' => 'fast' } }
  values = { 'apps-secrets' => { 'runtime' => secret } }
  raw = "file.txt: Ym9keQ==\n"
  [raw, { '_default' => raw }, { '^prod.*$' => raw },
   { 'production' => raw, 'dev' => 'not-a-map' },
   { 'production' => raw, 'dev' => '{{ fail "unselected branch" }}' },
   { '_default' => '{{ fail "unselected branch" }}', 'production' => 'file.txt: {{ "body" | b64enc }}' }].each do |data|
    secret['data'] = data
    assert(object(render(values), 'Secret')['data'] == { 'MODE' => 'ZmFzdA==', 'file.txt' => 'Ym9keQ==' }, 'raw Secret data or envVars lost')
  end
  [false, true].each do |merge|
    secret['mergeEnvVarsIntoData'] = merge
    %w[_default production].each do |branch|
      secret['data'] = { branch => '', 'dev' => raw }
      assert(object(render(values), 'Secret')['data'] == { 'MODE' => 'ZmFzdA==' }, 'unselected Secret data exposed')
    end
  end
end
tests['Secret data does not import another environment on invalid selection'] = proc do
  ['prod_key: YQ==', '{{ fail "unselected template" }}'].each do |production|
    secret = { 'enabled' => true, 'data' => { 'production' => production, 'dev' => 'not-a-map' } }
    begin
      render('global' => { 'env' => 'dev' }, 'apps-secrets' => { 'runtime' => secret })
    rescue RuntimeError => e
      assert(e.message.include?('E_SECRET_DATA_AMBIGUOUS'), 'ambiguous data not diagnosed')
      assert(!e.message.match?(/prod_key|YQ==|not-a-map|unselected template/), 'unselected Secret data exposed')
      next
    end
    raise 'other environments were included as files'
  end
end
tests['Secret data duplicate keys'] = proc do
  secret = { 'enabled' => true, 'mergeEnvVarsIntoData' => true, 'envVars' => { 'MODE' => 'private-value' }, 'data' => "MODE: Ym9keQ==\n" }
  begin
    render('apps-secrets' => { 'runtime' => secret })
  rescue RuntimeError => e
    assert(e.message.include?('E_SECRET_DATA_CONFLICT'), 'expected a Secret data conflict')
    assert(!e.message.match?(/private-value|Ym9keQ==/), 'conflict leaked Secret data')
    next
  end
  raise 'duplicate Secret key accepted'
end
tests['Secret data invalid raw block'] = proc do
  secret = { 'enabled' => true, 'mergeEnvVarsIntoData' => true, 'data' => { '_default' => 'KEY: Ym9keQ==', 'production' => 'KEY: private-value' } }
  begin
    render('apps-secrets' => { 'runtime' => secret })
  rescue RuntimeError => e
    assert(e.message.include?('E_SECRET_DATA'), 'expected a raw Secret data error')
    assert(!e.message.match?(/private-value|Ym9keQ==/), 'error leaked Secret data')
    next
  end
  raise 'invalid raw Secret data accepted'
end
tests['managed file checksum boundaries'] = proc do
  files = { 'first' => { 'mountPath' => '/etc/first', 'content' => 'abc' },
            'second' => { 'mountPath' => '/etc/second', 'content' => 'def' } }
  values = workload('apps-stateless', {}, { 'configFiles' => files })
  legacy = object(render(values), 'Deployment').dig('spec', 'template', 'metadata', 'annotations', 'checksum/config')
  assert(legacy == Digest::SHA256.hexdigest('abcdef'), 'upgrade alone must not restart the Pod')
  values['apps-stateless']['review']['useConfigChecksumV2'] = true
  old = render(values)
  files['first']['content'] = 'ab'
  files['second']['content'] = 'cdef'
  fresh = render(values)
  assert(pod(old) == pod(fresh), 'scenario changed Pod spec')
  checksum = proc { |docs| object(docs, 'Deployment').dig('spec', 'template', 'metadata', 'annotations', 'checksum/config') }
  assert(checksum.call(old) != checksum.call(fresh), 'changes to two files left the Pod checksum unchanged')
  files.delete('second')
  assert(checksum.call(render(values)) == Digest::SHA256.hexdigest('ab'), 'single-file checksum changed')
  values['apps-stateless']['review']['containers']['main']['configFilesYAML'] = {
    'external.yaml' => { 'name' => 'external', 'mountPath' => '/etc/external.yaml' }
  }
  assert(checksum.call(render(values)) == Digest::SHA256.hexdigest('abnull'), 'external reference triggered a rollout')
end
tests['secretEnvVars checksum'] = proc do
  values = workload('apps-stateless', {}, { 'secretEnvVars' => { 'TOKEN' => 'old', 'OTHER' => 'constant' } })
  old = render(values)
  values['apps-stateless']['review']['containers']['main']['secretEnvVars']['TOKEN'] = 'new'
  fresh = render(values)
  checksum = proc { |docs| object(docs, 'Deployment').dig('spec', 'template', 'metadata', 'annotations', 'checksum/config') }
  assert(object(old, 'Secret')['data'] != object(fresh, 'Secret')['data'], 'Secret unchanged')
  assert(checksum.call(old) != checksum.call(fresh), 'secret change leaves pod checksum unchanged')
  assert(checksum.call(fresh).match?(/\A[a-f0-9]{64}\z/), 'checksum exposes secret data')
  values['apps-stateless']['review']['containers']['main']['secretEnvVars'] = { 'OTHER' => 'constant', 'TOKEN' => 'new', '__annotations__' => { 'example.com/note' => 'metadata-only' } }
  assert(checksum.call(render(values)) == checksum.call(fresh), 'order or Secret annotation changes checksum')
end
tests['secretEnvVars checksum template context'] = proc do
  values = workload('apps-stateless', {}, { 'secretEnvVars' => { 'TOKEN' => '{{ $.CurrentContainer.name }}' } })
  templated = render(values)
  values['apps-stateless']['review']['containers']['main']['secretEnvVars']['TOKEN'] = 'main'
  literal = render(values)
  assert(object(templated, 'Secret')['data'] == object(literal, 'Secret')['data'], 'equivalent inputs produce different Secret data')
  checksum = proc { |docs| object(docs, 'Deployment').dig('spec', 'template', 'metadata', 'annotations', 'checksum/config') }
  assert(checksum.call(templated) == checksum.call(literal), 'checksum uses different template context than managed Secret')
end
tests['secretEnvVars checksum resource boundaries'] = proc do
  first = { 'image' => { 'name' => 'alpine', 'staticTag' => '3' }, 'secretEnvVars' => { 'A' => '1' } }
  second = { 'image' => { 'name' => 'alpine', 'staticTag' => '3' }, 'secretEnvVars' => { 'B' => '2', 'C' => '3' } }
  values = workload('apps-stateless', { 'containers' => { 'first' => first, 'second' => second } })
  old = render(values)
  first['secretEnvVars']['B'] = second['secretEnvVars'].delete('B')
  fresh = render(values)
  secrets = proc { |docs| docs.select { |doc| doc['kind'] == 'Secret' }.to_h { |doc| [doc.dig('metadata', 'name'), doc['data']] } }
  assert(secrets.call(old) != secrets.call(fresh), 'moving env var did not change Secrets')
  assert(pod(old).fetch('containers') == pod(fresh).fetch('containers'), 'scenario changed Pod container references')
  checksum = proc { |docs| object(docs, 'Deployment').dig('spec', 'template', 'metadata', 'annotations', 'checksum/config') }
  assert(checksum.call(old) != checksum.call(fresh), 'moving env var between Secrets did not change checksum')
end
tests['certificate release annotations'] = proc do
  values = { 'global' => { 'env' => 'production', 'deploy' => {
    'enabled' => true, 'release' => 'v1', 'annotateAllWithRelease' => true }, 'releases' => { 'v1' => {} } },
    'apps-certificates' => { 'review' => { 'enabled' => true, 'host' => 'review.example.com',
      'annotations' => "example.com/owner: test\n" } } }
  annotations = object(render(values), 'Certificate').dig('metadata', 'annotations') || {}
  assert(annotations['helm-apps/release'] == 'v1', 'Certificate lacks release annotation')
  assert(annotations['example.com/owner'] == 'test', 'Certificate custom annotation lost')
end

tests['canonical combined contract fixture'] = proc do
  values = YAML.safe_load(File.read(File.join(ROOT, 'tests/contracts/values.review-regressions.yaml')))
  docs = render(values)
  names = docs.select { |doc| doc['kind'] == 'Deployment' }.map { |doc| doc.dig('metadata', 'name') }
  assert(names.sort == %w[review z-followup], "child renderer leaked into siblings: #{names}")
  review = pod(docs)
  env = review.fetch('containers').first.fetch('env')
  assert(env.any? { |entry| entry['name'] == 'APP_MODE' && entry['value'] == 'local-override' }, 'scalar env override lost')
  assert(review.fetch('volumes').any? { |volume| volume['name'] == 'scratch' }, 'container volume absent')
  runtime = docs.find { |doc| doc['kind'] == 'ConfigMap' && doc.dig('metadata', 'name') == 'review-runtime' }
  assert(runtime && runtime.dig('data', 'parent') == 'review', 'child lost parent context')
end

failures = []
Dir.mktmpdir('helm-apps-workloads-') do |dir|
  @chart = File.join(dir, 'consumer')
  FileUtils.cp_r(File.join(ROOT, 'tests/regressions/workloads'), @chart)
  FileUtils.cp(File.join(ROOT, 'tests/.helm/values.schema.json'), File.join(@chart, 'values.schema.json'))
  FileUtils.mkdir_p(File.join(@chart, 'charts'))
  out, err, status = Open3.capture3('helm', 'package', File.join(ROOT, 'charts/helm-apps'), '--destination', File.join(@chart, 'charts'))
  abort "library package failed: #{out}#{err}" unless status.success?
  tests.each do |name, test|
    next if FILTER && !name.include?(FILTER)
    begin
      test.call
      puts "PASS #{name}"
    rescue => e
      failures << name
      warn "FAIL #{name}: #{e.message}"
    end
  end
end
abort "#{failures.length} workload regression(s) failed" unless failures.empty?
puts 'Workload regressions passed'
