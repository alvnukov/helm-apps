{{- define "apps-helpers.generateVolumes" }}
    {{- $ := index . 0 }}
    {{- $RelatedScope := index . 1 }}
      {{- /* Loop through containers to generate Pod volumes */ -}}
      {{- range $_, $containersType := list "initContainers" "containers" }}
      {{- range $_containerName, $_container := index $.CurrentApp $containersType }}
      {{- if include "fl.isTrue" (list $ . .enabled) }}
      {{- $_ := set . "name" $_containerName }}
      {{- $_ = set $ "CurrentContainer" $_container }}
      {{- /* Mount ConfigMaps created by "configFiles:" option as volumes */ -}}
      {{- range $configFileName, $_ := .configFiles }}
      {{- $configMapName := "" }}
      {{- if include "fl.value" (list $ . .content) }}
      {{- $_ := set . "name" (print "config-" $containersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $configFileName | include "fl.formatStringAsDNSLabel") }}
      {{- $configMapName = .name }}
      {{- else }}
      {{- $configMapName = include "fl.value" (list $ . .name) }}
      {{- if not $configMapName }}
      {{- include "apps-utils.error" (list $ "E_CONFIG_FILE_SOURCE" (printf "configFiles.%s must define content or name (container '%s')" $configFileName $.CurrentContainer.name) "set content to create ConfigMap automatically, or set name to mount existing ConfigMap" "docs/reference-values.md#param-configfiles") }}
      {{- end }}
      {{- end }}
- name: {{ print "config-" $containersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $configFileName | include "fl.formatStringAsDNSLabel" | quote }}
  configMap:
    name: {{ $configMapName | quote }}
      {{- with include "fl.value" (list $ . .defaultMode) }}
    defaultMode: {{ . }}
      {{- end }}
      {{- end }}
      {{- range $configFileName, $_ := .configFilesYAML }}
      {{- $configMapName := "" }}
      {{- if kindIs "map" .content }}
      {{- $_ := set . "name" (print "config-yaml-" $containersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $configFileName | include "fl.formatStringAsDNSLabel") }}
      {{- $configMapName = .name }}
      {{- else }}
      {{- $configMapName = include "fl.value" (list $ . .name) }}
      {{- if not $configMapName }}
      {{- include "apps-utils.error" (list $ "E_CONFIG_FILE_SOURCE" (printf "configFilesYAML.%s must define content or name (container '%s')" $configFileName $.CurrentContainer.name) "set content map to create ConfigMap automatically, or set name to mount existing ConfigMap" "docs/reference-values.md#param-configfilesyaml") }}
      {{- end }}
      {{- end }}
- name: {{ print "config-yaml-" $containersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $configFileName | include "fl.formatStringAsDNSLabel" | quote }}
  configMap:
    name: {{ $configMapName | quote }}
      {{- with include "fl.value" (list $ . .defaultMode) }}
    defaultMode: {{ . }}
      {{- end }}
      {{- end }}
      {{- /* Mount Secrets created by "secretConfigFiles:" option as volumes */ -}}
      {{- range $secretConfigFileName, $_ := .secretConfigFiles }}
      {{- $secretName := "" }}
      {{- if include "fl.value" (list $ . .content) }}
      {{- $_ := set . "name" (print "config-" $containersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $secretConfigFileName | include "fl.formatStringAsDNSLabel") }}
      {{- $secretName = .name }}
      {{- else }}
      {{- $secretName = include "fl.value" (list $ . .name) }}
      {{- if not $secretName }}
      {{- include "apps-utils.error" (list $ "E_CONFIG_FILE_SOURCE" (printf "secretConfigFiles.%s must define content or name (container '%s')" $secretConfigFileName $.CurrentContainer.name) "set content to create Secret automatically, or set name to mount existing Secret" "docs/reference-values.md#param-secretconfigfiles") }}
      {{- end }}
      {{- end }}
      {{- if $secretName }}
- name: {{ print "config-" $containersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $secretConfigFileName | include "fl.formatStringAsDNSLabel" | quote }}
  secret:
    secretName: {{ $secretName | quote }}
    {{- with include "fl.value" (list $ . .defaultMode) }}
    defaultMode: {{ . }}
    {{- end }}
      {{- end }}
      {{- end }}
      {{- end }}
      {{- end }}
      {{- end }}
{{- end -}}

{{- /* Resolve mountPath once per Pod so even a non-deterministic tpl matches the claim. */ -}}
{{- define "apps-helpers.persistentVolumeMount" -}}
{{- $ := index . 0 -}}
{{- $type := index . 1 -}}
{{- $name := index . 2 -}}
{{- $volume := index . 3 -}}
{{- $key := printf "%s/%s/%s" $type $.CurrentContainer.name $name -}}
{{- if not (hasKey $ "__persistentMounts") }}{{ $_ := set $ "__persistentMounts" dict }}{{ end -}}
{{- if not (hasKey $.__persistentMounts $key) -}}
  {{- $path := $volume.mountPath -}}
  {{- if include "fl.isTrue" (list $ $.CurrentApp $.CurrentApp.useVolumeClaimTemplatesV2) -}}
    {{- $path = include "fl.value" (list $ $volume $path) -}}
  {{- end -}}
  {{- $claim := print $name "-" $type "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $path | include "fl.formatStringAsDNSLabel" -}}
  {{- $_ := set $.__persistentMounts $key (dict "name" $claim "mountPath" $path | toJson) -}}
{{- end -}}
{{- index $.__persistentMounts $key -}}
{{- end -}}

{{- /* Mount config files from ConfigMaps created by "configFiles:" option */ -}}
{{- define "apps-helpers.generateVolumeMounts" }}
    {{- $ := index . 0 }}
    {{- $RelatedScope := index . 1 }}
    {{- range $configFileName, $configFile := $.CurrentContainer.configFiles }}
    {{- if or (include "fl.value" (list $ . .content)) (include "fl.value" (list $ . .name)) }}
- name: {{ print "config-" $.CurrentApp._currentContainersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $configFileName | include "fl.formatStringAsDNSLabel" | quote }}
  subPath: {{ $configFileName | quote }}
  mountPath: {{ include "fl.valueQuoted" (list $ . .mountPath) }}
    {{- end }}
    {{- end }}
    {{- range $configFileName, $configFile := $.CurrentContainer.configFilesYAML }}
    {{- if or (kindIs "map" .content) (include "fl.value" (list $ . .name)) }}
- name: {{ print "config-yaml-" $.CurrentApp._currentContainersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $configFileName | include "fl.formatStringAsDNSLabel" | quote }}
  subPath: {{ $configFileName | quote }}
  mountPath: {{ include "fl.valueQuoted" (list $ . .mountPath) }}
    {{- end }}
    {{- end }}
    {{- /* Mount secret files from Secrets created by "secretConfigFiles:" option */ -}}
    {{- range $secretConfigFileName, $secretConfigFile := $.CurrentContainer.secretConfigFiles }}
    {{- if or (include "fl.value" (list $ . .content)) (include "fl.value" (list $ . .name)) }}
- name: {{ print "config-" $.CurrentApp._currentContainersType "-" $.CurrentApp.name "-" $.CurrentContainer.name "-" $secretConfigFileName | include "fl.formatStringAsDNSLabel" | quote }}
  subPath: {{ $secretConfigFileName | quote }}
  mountPath: {{ include "fl.valueQuoted" (list $ . .mountPath) }}
    {{- end }}
    {{- end }}
    {{- /* Mount persistantVolumes */ -}}
    {{- range $persistantVolumeName, $persistantVolume := $.CurrentContainer.persistantVolumes }}
    {{- $mount := include "apps-helpers.persistentVolumeMount" (list $ $.CurrentApp._currentContainersType $persistantVolumeName $persistantVolume) | fromJson }}
- name: {{ $mount.name | quote }}
  mountPath: {{ $mount.mountPath | quote }}
    {{- end }}
{{- end -}}

{{- define "apps-helpers.generateContainers" }}
    {{- $ := index . 0 }}
    {{- $RelatedScope := index . 1 }}
    {{- $containers := index . 2 }}
    {{- include "apps-utils.enterScope" (list $ "containers") -}}

    {{- range $_containerName, $_container := $containers }}
    {{- include "apps-utils.enterScope" (list $ $_containerName) -}}
    {{- if not (hasKey . "enabled") }}
    {{- $_ := set . "enabled" true }}
    {{- end }}
    {{- if include "fl.isTrue" (list $ . .enabled) }}
    {{- $_ := set . "name" $_containerName }}
    {{- $_ = set $ "CurrentContainer" $_container }}
    {{- include "apps-compat.normalizeContainerSpec" (list $ .) }}
- name: {{ include "fl.valueQuoted" (list $ . .name) }}
  image: {{ include "fl.generateContainerImageQuoted" (list $ . .image) }}
  {{- with (include "apps-helpers.genereteContainersEnv" (list $ .) | trim) }}
  env:
    {{- . | nindent 2 }}
  {{- end }}
  {{- with (include "apps-helpers.genereteContainersEnvFrom" (list $ .) | trim) }}
  envFrom:
    {{- . | nindent 2 }}
  {{- end }}
  {{- $resources := include "fl.generateContainerResources" (list $ . .resources) | trim }}
  {{- with $resources }}
  resources:
    {{- . | nindent 4 }}
  {{- end }}
  {{- $volumeMounts := include "apps-compat.renderListItems" (list $ . "volumeMounts" .volumeMounts) | trim }}
  {{- $volumeMounts = list $volumeMounts (include "apps-helpers.generateVolumeMounts" (list $ .) | trim) | join "\n" | trim }}
  {{- with $volumeMounts }}
  volumeMounts:{{ print $volumeMounts | trim | nindent 2 }}
  {{- end -}}
  {{- $specsContainers := dict -}}
  {{- $_ = set $specsContainers "Lists" ( list "args" "command" "ports" "resizePolicy") -}}
  {{- $_ = set $specsContainers "Maps" (list "lifecycle" "livenessProbe" "readinessProbe" "securityContext" "startupProbe") -}}
  {{- $_ = set $specsContainers "Strings" (list "imagePullPolicy" "restartPolicy" "terminationMessagePath" "terminationMessagePolicy" "workingDir") -}}
  {{- $_ = set $specsContainers "Bools" (list "stdin" "stdinOnce" "tty" ) -}}
  {{- with include "apps-utils.generateSpecs" (list $ . $specsContainers) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
  {{- with include "apps-compat.renderRaw" (list $ . .extraFields) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
{{- end }}
{{- include "apps-utils.leaveScope" $ }}
{{- end }}
{{- include "apps-utils.leaveScope" $ }}
{{- end -}}

{{- define "apps-helpers.podTemplate" }}
    {{- $ := index . 0 }}
    {{- $RelatedScope := index . 1 }}
{{- with $RelatedScope }}
{{- $_ := set . "__DO_NOT_ANNOTATE_WITH_LIB_VERSION__" true }}
{{- include "apps-compat.normalizePodSpec" (list $ .) -}}
{{- include "apps-helpers.metadataGenerator" (list $ .) }}
spec:
  {{- $_ := set $.CurrentApp "_currentContainersType" "initContainers" }}
  {{- with (include "apps-helpers.generateContainers" (list $ . .initContainers) | trim) }}
  initContainers:
  {{- . | nindent 2 }}
  {{- end }}
  {{- $_ = set $.CurrentApp "_currentContainersType" "containers" }}
  containers:
  {{- include "apps-helpers.generateContainers" (list $ . .containers) | trim | nindent 2 }}
  {{- $_ = unset $ "__persistentMounts" }}
  {{- $specsTemplate := dict -}}
  {{- $_ = set $specsTemplate "Lists" ( list "tolerations" "imagePullSecrets" "hostAliases" "resourceClaims" "schedulingGates" "topologySpreadConstraints" "apps-specs.containers.volumes") -}}
  {{- $_ = set $specsTemplate "Maps" (list "affinity" "dnsConfig" "nodeSelector" "overhead" "readinessGates" "securityContext") -}}
  {{- $_ = set $specsTemplate "Strings" (list "dnsPolicy" "hostname" "nodeName" "preemptionPolicy" "priorityClassName" "restartPolicy" "runtimeClassName" "schedulerName" "serviceAccount" "serviceAccountName" "subdomain") -}}
  {{- $_ = set $specsTemplate "Numbers" (list "activeDeadlineSeconds" "priority" "terminationGracePeriodSeconds") -}}
  {{- $_ = set $specsTemplate "Bools" (list "automountServiceAccountToken" "enableServiceLinks" "hostIPC" "hostNetwork" "hostPID" "hostUsers" "setHostnameAsFQDN" "shareProcessNamespace") -}}
  {{- with include "apps-utils.generateSpecs" (list $ . $specsTemplate) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
  {{- with include "apps-compat.renderRaw" (list $ . .podSpecExtra) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
{{- $_ := set . "__specName__" "template"}}
{{- end }}
{{- end -}}

{{- define "apps-helpers.activateContainerForDefault" }}
{{- $ := . }}
{{- range $_, $containersType := list "initContainers" "containers" }}
{{- range $_containerName, $_container := index $.CurrentApp $containersType }}
{{- if not (hasKey . "enabled") }}
{{- $_ := set . "enabled" true }}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "apps-helpers.genereteContainersEnv" }}
    {{- $ := index . 0 }}
    {{- $RelatedScope := index . 1 }}
    {{- with $RelatedScope }}
    {{- if include "fl.isTrue" (list $ . $.CurrentApp.alwaysRestart) }}
    {{- if not (kindIs "map" .envVars) }}
    {{- $_ := set . "envVars" dict }}
    {{- end }}
    {{- $_ := set .envVars "FL_APP_ALWAYS_RESTART" (randAlphaNum 20) }}
    {{- end }}
    {{- if kindIs "map" .envYAML }}
    {{- include "apps-utils.enterScope" (list $ "envYAML") }}
    {{- $_ := set $ "CurrentEnvYAML" (dict "path" (list) "local" . "envs" .envYAML "startPathLength" (len $.CurrentPath)) }}
    {{- include "apps-helpers.generateEnvYAML" $ }}
    {{- include "apps-utils.leaveScope" $ }}
    {{- end }}
    {{- with include "apps.generateContainerEnvVars" (list $ . .envVars) | trim }}
    {{- . | nindent 0 }}
    {{- end }}
    {{- with (include "apps-compat.renderListItems" (list $ . "env" .env) | trim) }}
    {{- . | nindent 0}}
    {{- end }}
    {{- with (include "fl.generateContainerFromSecretsEnvVars" (list $ . .fromSecretsEnvVars) | trim) }}
    {{- . | nindent 0 }}
    {{- end }}

    {{- end }}
{{- end }}
{{- define "apps-helpers.genereteContainersEnvFrom" }}
    {{- $ := index . 0 }}
    {{- $RelatedScope := index . 1 }}
    {{- with $RelatedScope }}
    {{- with (include "apps-helpers.generateSharedEnvConfigMapsEnvFrom" (list $ .) | trim) }}
    {{- . | nindent 0 }}
    {{- end }}
    {{- with (include "apps-helpers.generateSharedEnvSecretsEnvFrom" (list $ .) | trim) }}
    {{- . | nindent 0 }}
    {{- end }}
    {{- with include "apps-compat.renderListItems" (list $ . "envFrom" .envFrom) | trim }}
    {{- . | nindent 0 }}
    {{- end }}
    {{- /* Mount envs from Secret created by "secretEnvVars:" option */ -}}
    {{- if include "apps-components.generateSecretEnvVarsData" (list $ . .secretEnvVars) }}
- secretRef:
    name: {{ print "envs-" $.CurrentApp._currentContainersType "-" $.CurrentApp.name "-" .name | include "fl.formatStringAsDNSLabel" | quote }}
    {{- end }}
    {{- end }}
{{- end }}

{{- define "apps-helpers.generateSharedEnvConfigMapsEnvFrom" }}
{{- $ := index . 0 }}
{{- $RelatedScope := index . 1 }}
{{- if and (hasKey $RelatedScope "sharedEnvConfigMaps") (kindIs "slice" $RelatedScope.sharedEnvConfigMaps) }}
{{- range $_, $configMapRef := $RelatedScope.sharedEnvConfigMaps }}
{{- $configMapName := include "fl.value" (list $ $RelatedScope $configMapRef) }}
{{- if $configMapName }}
- configMapRef:
    name: {{ $configMapName | quote }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{- define "apps-helpers.generateSharedEnvSecretsEnvFrom" }}
{{- $ := index . 0 }}
{{- $RelatedScope := index . 1 }}
{{- if and (hasKey $RelatedScope "sharedEnvSecrets") (kindIs "slice" $RelatedScope.sharedEnvSecrets) }}
{{- range $_, $secretRef := $RelatedScope.sharedEnvSecrets }}
{{- $secretName := include "fl.value" (list $ $RelatedScope $secretRef) }}
{{- if $secretName }}
- secretRef:
    name: {{ $secretName | quote }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{- define "apps-helpers.jobTemplate" }}
    {{- $ := index . 0 }}
    {{- $RelatedScope := index . 1 }}
{{- with $RelatedScope }}
{{- include "apps-compat.normalizeJobSpec" (list $ .) }}
spec:
  {{- $specs := dict }}
  {{- $_ := set $specs "Maps" (list "selector" "podFailurePolicy" "successPolicy") }}
  {{- $_ = set $specs "Strings" (list "completionMode" "managedBy" "podReplacementPolicy") }}
  {{- $_ = set $specs "Numbers" (list "activeDeadlineSeconds" "backoffLimit" "backoffLimitPerIndex" "completions" "maxFailedIndexes" "parallelism" "ttlSecondsAfterFinished") }}
  {{- /*
  JobSpec.suspend is 1.21+, but the app scope is shared with CronJobSpec, where
  suspend has always existed. Gate it here instead of unsetting it in the scope,
  so a CronJob on an older cluster keeps its own suspend.
  */ -}}
  {{- $jobBools := list "manualSelector" }}
  {{- if include "apps-compat.kubeAtLeast" (list $ "1.21") }}
  {{- $jobBools = append $jobBools "suspend" }}
  {{- end }}
  {{- $_ = set $specs "Bools" $jobBools }}
  {{- with include "apps-utils.generateSpecs" (list $ . $specs) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
  {{- with include "apps-compat.renderRaw" (list $ . .jobTemplateExtraSpec) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
  template:{{ include "apps-helpers.podTemplate" (list $ .) | trim | nindent 4 }}
{{- end }}
{{- end -}}

{{- define "apps-helpers.generateAnnotations" }}
    {{- $ := index . 0 }}
    {{- $RelatedScope := index . 1 }}
{{- with $RelatedScope }}
{{- $annotationsMap := dict }}
{{- $libAnnotations := dict }}
{{- if and (hasKey $.CurrentApp "__annotations__") (kindIs "map" $.CurrentApp.__annotations__) }}
{{- $annotationsMap = $.CurrentApp.__annotations__ | mustDeepCopy }}
{{- end }}
{{- if hasKey $.CurrentApp "werfWeight" }}
{{- $_ := set $libAnnotations "werf.io/weight" (include "fl.value" (list $ . $.CurrentApp.werfWeight)) }}
{{- end }}
{{- $releaseAnnotationValue := "" }}
{{- $releaseLogicDisabled := eq (include "apps-release.logicDisabled" $ | trim) "true" }}
{{- if and (not $releaseLogicDisabled) (hasKey $ "CurrentReleaseVersion") }}
{{- $releaseAnnotationValue = include "fl.value" (list $ . $.CurrentReleaseVersion) | trim }}
{{- else }}
{{- $deploy := dict }}
{{- if and (hasKey $.Values "global") (kindIs "map" $.Values.global) (hasKey $.Values.global "deploy") (kindIs "map" $.Values.global.deploy) }}
{{- $deploy = $.Values.global.deploy }}
{{- end }}
{{- $annotateAllWithRelease := false }}
{{- if and (kindIs "map" $deploy) (hasKey $deploy "annotateAllWithRelease") }}
{{- if include "fl.isTrue" (list $ . $deploy.annotateAllWithRelease) }}
{{- $annotateAllWithRelease = true }}
{{- end }}
{{- end }}
{{- if and (not $releaseLogicDisabled) $annotateAllWithRelease }}
{{- if not (hasKey $deploy "release") }}
{{- include "apps-utils.error" (list $ "E_RELEASE_ANNOTATE_REQUIRED" "global.deploy.annotateAllWithRelease=true requires global.deploy.release" "set global.deploy.release for current global.env or disable annotateAllWithRelease" "docs/reference-values.md#param-global-deploy") }}
{{- end }}
{{- $releaseAnnotationValue = include "fl.value" (list $ . $deploy.release) | trim }}
{{- if empty $releaseAnnotationValue }}
{{- include "apps-utils.error" (list $ "E_RELEASE_EMPTY" "global.deploy.release resolved to empty value" "set non-empty global.deploy.release for current global.env" "docs/reference-values.md#param-global-deploy") }}
{{- end }}
{{- end }}
{{- end }}
{{- if not (empty $releaseAnnotationValue) }}
{{- $_ := set $libAnnotations "helm-apps/release" $releaseAnnotationValue }}
{{- end }}
{{- if and (not $releaseLogicDisabled) (hasKey $.CurrentApp "CurrentAppVersion") }}
{{- $_ := set $libAnnotations "helm-apps/app-version" (include "fl.value" (list $ . $.CurrentApp.CurrentAppVersion)) }}
{{- end }}
{{- $libVersion := include "apps-version.getLibraryVersion" $ | trim }}
{{- with $libVersion }}
{{- if not (eq . "_FLANT_APPS_LIBRARY_VERSION_") }}
{{- if not $RelatedScope.__DO_NOT_ANNOTATE_WITH_LIB_VERSION__ }}
{{- $_ := set $libAnnotations  "helm-apps/version" . }}
{{- end }}
{{- end }}
{{- end }}
{{- $userAnnotations := fromYaml (include "fl.value" (list $ . $.CurrentApp.annotations)) }}
{{- $relatedScopeAnnotations := fromYaml (include "fl.value" (list $ . .annotations)) }}
{{- $relatedScopeInternalAnnotations := dict }}
{{- if hasKey . "__annotations__" }}
{{- if kindIs "map" .__annotations__ }}
{{- $relatedScopeInternalAnnotations = .__annotations__ | mustDeepCopy }}
{{- else }}
{{- $relatedScopeInternalAnnotations = fromYaml (include "fl.value" (list $ . .__annotations__)) }}
{{- end }}
{{- end }}
{{- $annotationsMap = mergeOverwrite $annotationsMap $userAnnotations $relatedScopeAnnotations $relatedScopeInternalAnnotations $libAnnotations }}
{{- if and (hasKey . "__sanitizeHookDeletePolicy") .__sanitizeHookDeletePolicy (hasKey $annotationsMap "helm.sh/hook-delete-policy") }}
{{- $hookDeletePolicies := list }}
{{- range $policy := splitList "," (toString (get $annotationsMap "helm.sh/hook-delete-policy")) }}
{{- $trimmedPolicy := trim $policy }}
{{- if and $trimmedPolicy (ne $trimmedPolicy "hook-succeeded") }}
{{- $hookDeletePolicies = append $hookDeletePolicies $trimmedPolicy }}
{{- end }}
{{- end }}
{{- if gt (len $hookDeletePolicies) 0 }}
{{- $_ := set $annotationsMap "helm.sh/hook-delete-policy" (join "," $hookDeletePolicies) }}
{{- else }}
{{- $_ := set $annotationsMap "helm.sh/hook-delete-policy" "before-hook-creation" }}
{{- end }}
{{- end }}
  {{- if gt (len $annotationsMap) 0 }}
annotations:
{{- range $a, $v := $annotationsMap }}
  {{ $a }}: {{ $v | quote }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{- define "apps-helpers.metadataGenerator" -}}
{{- $ := index . 0 -}}
{{- $RelatedScope := index . 1 -}}
{{- with $RelatedScope }}
metadata:
  {{- if hasKey . "name" }}
  name: {{ include "fl.value" (list $ . .name) | quote }}
  {{- else }}
  name: {{ $.CurrentApp.name | quote }}
  {{- end }}
  {{- with include "apps-helpers.generateAnnotations" (list $ .) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
  labels:
{{- include "fl.generateLabels" (list $ . $.CurrentApp.name) | trim | nindent 4 }}
  {{- with include "fl.value" (list $ . .labels) | trim }}
  {{- . | nindent 4 }}
  {{- end }}
{{- end }}
{{- end -}}

{{- define "apps-helpers.generateHPAMetrics" }}
{{- $ := index . 0 }}
{{- $RelatedScope := index . 1 }}
{{- include "apps-utils.enterScope" (list $ "metrics") }}
{{- with $RelatedScope }}
{{- range $metricName, $metric := .horizontalPodAutoscaler.metrics }}
{{- if include "fl.isTrue" (list $ $RelatedScope .enabled) }}
{{- include "apps-utils.enterScope" (list $ $metricName) }}
{{- if has $metricName (list "cpu" "memory") }}
- type: Resource
  resource:
    name: {{ $metricName }}
    target:
      type: Utilization
      averageUtilization: {{ include "apps-utils.requiredValue" (list $ . "averageUtilization") }}
{{- else }}
{{ $type :=  include "apps-utils.requiredValue" (list $ . "type") }}
{{- if eq $type "Object"}}
- type: Object
  object:
    describedObject:
      apiVersion: v1
      kind: {{ include "apps-utils.requiredValue" (list $ . "kind") }}
      name: {{ $metricName }}
    metric:
      name: {{ include "apps-utils.requiredValue"  (list $ . "customMetricResourceName") }}
    target:
      type: Value
      value: {{ include "apps-utils.requiredValue" (list $ . "targetValue") }}
{{- end }}
{{- end }}
{{- include "apps-utils.leaveScope" $ }}
{{- end }}
{{- end }}
{{- end }}
{{- include "apps-utils.leaveScope" $ }}
{{- end -}}

{{- define "apps-helpers.generateEnvYAML" }}
    {{- $ := . }}
    {{- $envs := $.CurrentEnvYAML.envs }}
    {{- range $CurrentEnvKey, $CurrentEnvDict := $envs }}
    {{- include "apps-utils.enterScope" (list $ $CurrentEnvKey) }}
    {{- if kindIs "map" $CurrentEnvDict }}
    {{- if hasKey $CurrentEnvDict "_default" }}
    {{- if not (kindIs "map" $.CurrentContainer.envVars) }}
    {{- $_ := set $.CurrentContainer "envVars" dict }}
    {{- end }}
    {{- $envName := slice $.CurrentPath $.CurrentEnvYAML.startPathLength | join "_" | upper }}
    {{- if hasKey $CurrentEnvDict "name" }}
    {{- $envName = $CurrentEnvDict.name }}
    {{- end }}
    {{- if hasKey $.CurrentContainer.envVars $envName }}
    {{- if kindIs "map" (index $.CurrentContainer.envVars $envName) }}
    {{- $_ := set $.CurrentContainer.envVars $envName (mergeOverwrite $CurrentEnvDict (index $.CurrentContainer.envVars $envName)) }}
    {{- end }}
    {{- else }}
    {{- $_ := set $.CurrentContainer.envVars $envName $CurrentEnvDict }}
    {{- end }}
    {{- end }}
    {{- $_ := set $.CurrentEnvYAML "envs" $CurrentEnvDict }}
    {{- include "apps-helpers.generateEnvYAML" $ }}
    {{- else }}
    {{- end }}
    {{- include "apps-utils.leaveScope" $ }}
    {{- end }}
{{- end }}

{{- define "apps-helpers.generateConfigYAML" }}

  {{- include "apps-helpers._generateConfigYAML" . }}
  {{- $content := index . 2 }}
  {{- $indicatorMap := dict "indicator" false }}
  {{- include "apps-helpers._generateConfigYAML.clean" (list $content $indicatorMap) }}
{{- end }}
{{- define "apps-helpers._generateConfigYAML" }}
    {{- $ := index . 0 }}
    {{- $owner := index . 1 }}
    {{- $content := index . 2 }}
    {{- $contentName := index . 3 }}
    {{- $currentEnv := include "fl.currentEnv" (list $) | trim }}
    {{- range $CurrentKey, $CurrentDict := $content }}
    {{- include "apps-utils.enterScope" (list $ $CurrentKey) }}
    {{- if kindIs "map" $CurrentDict }}
    {{- if hasKey $CurrentDict "_default" }}
    {{- $val := index $CurrentDict "_default" }}
    {{- if and (ne $currentEnv "") (hasKey $CurrentDict $currentEnv) }}
    {{- $val = index $CurrentDict $currentEnv }}
    {{- else if and (ne $currentEnv "") (eq (include "_fl.getValueRegex" (list $ $CurrentDict $currentEnv)) "") }}
    {{- $val = $._CurrentFuncResult }}
    {{- end }}
    {{- if kindIs "string" $val }}
    {{- $_ := set $content $CurrentKey (include "fl.value" (list $ . $CurrentDict))}}
    {{- else if kindIs "invalid" $val }}
    {{- $_ := unset $content $CurrentKey }}
    {{- if eq (len $owner) 0 }}
    {{- $_ := unset $owner $contentName }}
    {{- end }}
    {{- else }}
    {{- $_ := set $content $CurrentKey  $val }}
    {{- end }}
    {{- else }}
    {{- include "apps-helpers.generateConfigYAML" (list $ $content $CurrentDict $CurrentKey) }}
    {{- end }}
    {{- end }}
    {{- include "apps-utils.leaveScope" $ }}
    {{- end }}
{{- end }}
{{- define "apps-helpers._generateConfigYAML.clean" }}
{{- $content := index . 0 }}
{{- $indicatorMap := index . 1 }}
{{- range $CurrentKey, $CurrentDict := $content }}
{{- if kindIs "map" $CurrentDict }}
{{- if eq (len $CurrentDict) 0 }}
{{- $_ := set $indicatorMap "indicator" true }}
{{- $_ = unset $content $CurrentKey }}
{{- else }}
{{- $i := dict "indicator" true }}
{{- range $_,$_ := until 10 }}
{{- if $i.indicator }}
{{- $_ := set $i "indicator" false }}
{{- include "apps-helpers._generateConfigYAML.clean" (list $CurrentDict $i) }}
{{- if $i.indicator }}
{{- $_ := set $indicatorMap "indicator" true }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
