{{- define "apps-secrets" }}
  {{- $ := index . 0 }}
  {{- $RelatedScope := index . 1 }}
    {{- if not (kindIs "invalid" $RelatedScope) }}
  {{- $_ := set $RelatedScope "__GroupVars__" (dict "type" "apps-secrets" "name" "apps-secrets") }}
  {{- include "apps-utils.renderApps" (list $ $RelatedScope) }}
{{- end -}}
{{- end -}}

{{- define "apps-secrets.isEncodedMap" -}}
{{- $valid := kindIs "map" . -}}
{{- if $valid -}}
  {{- range $value := . -}}
    {{- if or (not (kindIs "string" $value)) (not (regexMatch "^([A-Za-z0-9+/]{4})*([A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$" ($value | replace "\n" "" | replace "\r" ""))) -}}
      {{- $valid = false -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if $valid }}true{{ end -}}
{{- end -}}

{{- define "apps-secrets.render" }}
{{- $ := . }}
{{- $_ := set $ "CurrentSecret" $.CurrentApp }}
{{- with $.CurrentApp }}
apiVersion: v1
kind: Secret
{{- include "apps-helpers.metadataGenerator" (list $ .) }}
{{- with include "apps-compat.renderRaw" (list $ . .extraFields) | trim }}
{{- . | nindent 0 }}
{{- end }}
type: {{ include "fl.value" (list $ . .type) | default "Opaque" }}
{{- $merge := include "fl.isTrue" (list $ . .mergeEnvVarsIntoData) }}
{{- $selected := include "fl.value" (list $ . .data) | trim }}
{{- $files := and (kindIs "map" .data) (not (hasKey .data "_default")) }}
{{- $data := dict }}
{{- if and $selected (or $merge $files) }}
  {{- /* Wrap the YAML so a parser error cannot become an entry in Secret.data. */}}
  {{- $data = (fromYaml (print "data:" ($selected | nindent 2))).data }}
  {{- if include "apps-secrets.isEncodedMap" $data }}
    {{- $files = false }}
  {{- else if not $files }}
    {{- include "apps-utils.error" (list $ "E_SECRET_DATA" "invalid raw Secret data" "provide a YAML map of base64 strings" "docs/reference-values.md#param-apps-secrets") }}
  {{- end }}
{{- else if and $files (include "apps-compat.hasEnvValueSelection" (list $ .data)) }}
  {{- /* An empty selected branch must not pull in files from other environments. */}}
  {{- $files = false }}
{{- end }}
{{- if and $selected $files }}
  {{- /* A file named like the environment can be plain text. Do not render ambiguous siblings. */}}
  {{- $currentEnv := include "fl.currentEnv" (list $) | trim }}
  {{- range $name, $branch := .data }}
    {{- if and (ne $name $currentEnv) (kindIs "string" $branch) }}
      {{- if or (contains "{{" $branch) (contains "$fl.value{" $branch) (include "apps-secrets.isEncodedMap" (fromYaml (print "data:" ($branch | nindent 2))).data) }}
        {{- include "apps-utils.error" (list $ "E_SECRET_DATA_AMBIGUOUS" "cannot distinguish Secret files from environment branches" "use data._default for environment selection or a raw YAML map of base64 strings" "docs/reference-values.md#param-apps-secrets") }}
      {{- end }}
    {{- end }}
  {{- end }}
{{- end }}
data:
{{- if and $selected (not $files) (not $merge) }}
  {{- /* In 1.x a raw block is authoritative. Even evaluating envVars can fail or expose unused values. */}}
  {{- $selected | nindent 2 }}
{{- else }}
{{- $env := include "fl.generateSecretEnvVars" (list $ . .envVars) | fromYaml }}
{{- if $files }}
{{- $data = include "fl.generateSecretData" (list $ . .data) | fromYaml }}
{{- end }}
{{- if $merge }}
{{- range $key, $_ := $data }}
{{- if hasKey $env $key }}
{{- include "apps-utils.error" (list $ "E_SECRET_DATA_CONFLICT" "duplicate key in Secret data and envVars" "use distinct keys" "docs/reference-values.md#param-apps-secrets") }}
{{- end }}
{{- end }}
{{- end }}
{{- with mergeOverwrite $env $data }}
{{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
