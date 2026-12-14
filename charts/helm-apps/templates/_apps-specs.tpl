{{- define "apps-specs.containers.volumes" }}
{{- $ := index . 0 }}
{{- $relativeScope := index . 1 }}
{{- with $relativeScope }}
{{- $sources := list (include "apps-compat.renderListResolved" (list $ . "volumes" .volumes) | trim) }}
{{- $hadContainer := hasKey $ "CurrentContainer" }}
{{- $previousContainer := $.CurrentContainer }}
{{- $hadContainersType := hasKey $.CurrentApp "_currentContainersType" }}
{{- $previousContainersType := $.CurrentApp._currentContainersType }}
{{- range $containersType := list "initContainers" "containers" }}
{{- range $containerName, $container := index $.CurrentApp $containersType }}
{{- if include "fl.isTrue" (list $ $container $container.enabled) }}
{{- $_ := set $container "name" $containerName }}
{{- $_ = set $ "CurrentContainer" $container }}
{{- $_ = set $.CurrentApp "_currentContainersType" $containersType }}
{{- $sources = append $sources (include "apps-compat.renderListResolved" (list $ $container "volumes" $container.volumes) | trim) }}
{{- end }}
{{- end }}
{{- end }}
{{- if $hadContainer }}
{{- $_ := set $ "CurrentContainer" $previousContainer }}
{{- else }}
{{- $_ := unset $ "CurrentContainer" }}
{{- end }}
{{- if $hadContainersType }}
{{- $_ := set $.CurrentApp "_currentContainersType" $previousContainersType }}
{{- else }}
{{- $_ := unset $.CurrentApp "_currentContainersType" }}
{{- end }}
{{- $volumes := include "apps-compat.joinLists" (append $sources (include "apps-helpers.generateVolumes" (list $ .) | trim)) }}
{{- if $volumes }}
{{- $names := dict }}
{{- range $volume := fromYamlArray $volumes }}
{{- if and (kindIs "map" $volume) (hasKey $volume "name") }}
{{- $name := toString $volume.name }}
{{- if hasKey $names $name }}
{{- include "apps-utils.error" (list $ "E_VOLUME_NAME_CONFLICT" (printf "duplicate pod volume name '%s'" $name) "use distinct names across app volumes, container volumes and managed config/secret volumes" "docs/reference-values.md#param-containers") }}
{{- end }}
{{- $_ := set $names $name true }}
{{- end }}
{{- end }}
{{ $volumes | nindent 0 }}
{{- end }}
{{- $_ := set . "__specName__" "volumes"}}
{{- end }}
{{- end }}

{{- define "apps-specs.selector" }}
{{- $ := index . 0 }}
{{- $relativeScope := index . 1 }}
{{- with $relativeScope }}
{{- $selector := include "fl.value" (list $ . .selector) }}
matchLabels:
{{- if empty $selector }}
{{- include "fl.generateSelectorLabels" (list $ . .name) | nindent 2 }}
{{- else }}
{{- $selector | nindent 2}}
{{- end }}
{{- $_ := set . "__specName__" "selector" }}
{{- end }}
{{- end }}

{{- define "apps-specs.serviceName" }}
{{- $ := index . 0 }}
{{- $relativeScope := index . 1 }}
{{- with $relativeScope }}
{{- if kindIs "invalid" .service }}
{{- .name }}
{{- else }}
{{- include "fl.value" (list $ . .service.name) }}
{{- end }}
{{- $_ := set . "__specName__" "serviceName"}}
{{- end }}
{{- end }}

{{- define "apps-specs.volumeClaimTemplates" }}
{{- $ := index . 0 }}
{{- $relativeScope := index . 1 }}
{{- with $relativeScope }}
{{- $claims := include "apps-compat.renderListResolved" (list $ . "volumeClaimTemplates" .volumeClaimTemplates) | trim }}
{{- $generated := include "apps-specs.generatedVolumeClaims" $ | trim }}
{{- include "apps-compat.joinLists" (list $claims $generated) | nindent 0 }}
{{- $_ := set . "__specName__" "volumeClaimTemplates"}}
{{- end }}
{{- end }}

{{- define "apps-specs.generatedVolumeClaims" }}
{{- /* Existing StatefulSets cannot change their claim templates during an upgrade. */ -}}
{{- $v2 := include "fl.isTrue" (list $ $.CurrentApp $.CurrentApp.useVolumeClaimTemplatesV2) }}
{{- range $_, $containersType := list "initContainers" "containers" }}
{{- range $_containerName, $_container := index $.CurrentApp $containersType }}
{{- if include "fl.isTrue" (list $ . .enabled) }}
{{- $_ := set . "name" $_containerName }}
{{- $_ = set $ "CurrentContainer" $_container }}
{{- range $persistantVolumeName, $persistantVolume := .persistantVolumes }}
{{- $mount := include "apps-helpers.persistentVolumeMount" (list $ $containersType $persistantVolumeName $persistantVolume) | fromJson }}
- metadata:
    name: {{ $mount.name }}
  spec:
    {{- if $v2 }}
    accessModes:{{ include "apps-compat.renderListResolved" (list $ . "accessModes" $persistantVolume.accessModes) | default "- ReadWriteOnce" | nindent 6 }}
    {{- else }}
    accessModes:{{ include "fl.value" (list $ . $persistantVolume.accessModes) | default "- ReadWriteOnce" | trim | nindent 6 }}
    {{- end }}
    resources:
      requests:
        storage: {{ include "fl.value" (list $ . $persistantVolume.size) }}
    {{- if $v2 }}
    {{- /* An empty string disables the default class. Missing or null keeps it. */}}
    {{- $class := $persistantVolume.storageClass }}
    {{- if kindIs "map" $class }}
    {{- $class = (include "apps-compat.selectEnvValueJson" (list $ (mergeOverwrite (dict "_default" nil) $class)) | fromJson).wrapper }}
    {{- end }}
    {{- if not (kindIs "invalid" $class) }}
    storageClassName: {{ include "fl.value" (list $ . $class) | quote }}
    {{- end }}
    {{- else }}
    storageClassName: {{ include "fl.value" (list $ . $persistantVolume.storageClass) }}
    {{- end }}
    volumeMode: Filesystem
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
