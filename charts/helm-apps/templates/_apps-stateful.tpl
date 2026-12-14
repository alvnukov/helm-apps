{{- define "apps-stateful" }}
  {{- $ := index . 0 }}
  {{- $RelatedScope := index . 1 }}
    {{- if not (kindIs "invalid" $RelatedScope) }}

  {{- $_ := set $RelatedScope "__GroupVars__" (dict "type" "apps-stateful" "name" "apps-stateful") }}
  {{- include "apps-utils.renderApps" (list $ $RelatedScope) }}
{{- end -}}
{{- end -}}

{{- define "apps-stateful.validateClaims" -}}
{{- $ := . -}}
{{- range $section := list "containers" "initContainers" -}}
  {{- range $name, $container := index $.CurrentApp $section -}}
    {{- if or (not (hasKey $container "enabled")) (include "fl.isTrue" (list $ $container $container.enabled)) -}}
    {{- $path := printf "apps-stateful.%s.%s.%s" $.CurrentApp.name $section $name -}}
    {{- if hasKey $container "persistentVolumes" -}}
      {{- include "apps-utils.error" (list $ "E_STRICT_UNKNOWN_KEY" "unknown key 'persistentVolumes'" "use persistantVolumes" "docs/reference-values.md#param-containers" (print $path ".persistentVolumes")) -}}
    {{- end -}}
    {{- if and (hasKey $container "persistantVolumes") (not (kindIs "map" $container.persistantVolumes)) -}}
      {{- include "apps-utils.error" (list $ "E_REQUIRED_VALUE" "persistantVolumes must be a map" "provide a map of named claims" "docs/reference-values.md#param-containers" (print $path ".persistantVolumes")) -}}
    {{- end -}}
    {{- range $volume, $claim := $container.persistantVolumes -}}
      {{- range $key := list "mountPath" "size" "storageClass" -}}
        {{- if not (and (kindIs "map" $claim) (hasKey $claim $key)) -}}
          {{- include "apps-utils.error" (list $ "E_REQUIRED_VALUE" (printf "missing required claim field '%s'" $key) "set mountPath, size and storageClass" "docs/reference-values.md#param-containers" (printf "%s.persistantVolumes.%s.%s" $path $volume $key)) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- end -}}

{{- define "apps-stateful.render" }}
{{- $ := . }}
{{- with $.CurrentApp }}
{{- if include "apps-compat.strictEnabled" (list $) }}
{{- $allowedKeys := include "apps-compat.workloadAllowedKeys" (list "apps-stateful") | fromJsonArray }}
{{- include "apps-compat.enforceAllowedKeys" (list $ . $allowedKeys (printf "apps-stateful.%s" $.CurrentApp.name)) }}
{{- if include "fl.isTrue" (list $ . .useVolumeClaimTemplatesV2) }}
{{- include "apps-stateful.validateClaims" $ }}
{{- end }}
{{- end }}
{{- if not .containers }}
{{- include "apps-utils.error" (list $ "E_APP_CONTAINERS_REQUIRED" (printf "app '%s' is enabled but containers are not configured" $.CurrentApp.name) "set containers.<name>.image or disable the app (enabled=false)" "docs/reference-values.md#param-containers") }}
{{- end }}
{{- /* Defaults values */ -}}
{{- if .service }}
{{- if include "fl.isTrue" (list $ . .service.enabled) }}
{{- if not .service.name }}
{{- $_ := set .service "name" .name }}
{{- end }}
{{- end }}
{{- end }}
{{- /* Defaults values end */ -}}
{{- $serviceAccount := include "apps-system.serviceAccount" $ -}}
apiVersion: apps/v1
kind: StatefulSet
{{- $_ := set . "__annotations__" dict -}}
{{- if .reloader }}
{{- $_ := set .__annotations__ "pod-reloader.deckhouse.io/auto" "true" }}
{{- else }}
{{- $_ := set . "__annotations__" (include "apps-components.generate-config-checksum" (list $ .) | fromYaml) }}
{{- end }}
{{- include "apps-helpers.metadataGenerator" (list $ .) }}
spec:
{{- include "apps-compat.normalizeStatefulSetSpec" (list $ .) -}}
{{- /* https://kubernetes.io/docs/reference/generated/kubernetes-api/v1.24/#statefulset-v1-apps */ -}}
{{- $specs := dict -}}
{{- $_ = set $specs "Maps" (list "apps-helpers.podTemplate" "apps-specs.selector" "ordinals" "persistentVolumeClaimRetentionPolicy" "updateStrategy") -}}
{{- $_ = set $specs "Numbers" (list "replicas" "minReadySeconds" "revisionHistoryLimit" "progressDeadlineSeconds") -}}
{{- $_ = set $specs "Strings" (list "apps-specs.serviceName" "podManagementPolicy") -}}
{{- $_ = set $specs "Lists" (list "apps-specs.volumeClaimTemplates") -}}
  {{- with include "apps-utils.generateSpecs" (list $ . $specs) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
  {{- with include "apps-compat.renderRaw" (list $ . .extraSpec) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
{{- $_ = unset . "__annotations__" -}}
{{- include "apps-components.generateConfigMapsAndSecrets" $ -}}
{{- include "apps-components.service" (list $ . .service) -}}
{{- include "apps-components.podDisruptionBudget" (list $ . .podDisruptionBudget) -}}
{{- include "apps-components.verticalPodAutoscaler" (list $ . .verticalPodAutoscaler "StatefulSet") -}}
{{- include "apps-deckhouse.metrics" $ -}}
{{ $serviceAccount -}}
{{- include "apps-utils.renderChildApps" $ -}}

{{- end }}
{{- end }}
