{{- define "apps-ingresses" }}
  {{- $ := index . 0 }}
  {{- $RelatedScope := index . 1 }}
    {{- if not (kindIs "invalid" $RelatedScope) }}
  {{- $_ := set $RelatedScope "__GroupVars__" (dict "type" "apps-ingresses" "name" "apps-ingresses") }}
  {{- include "apps-utils.renderApps" (list $ $RelatedScope) }}
  {{- end -}}
{{- end -}}

{{- define "apps-ingresses.render" }}
{{- $ := . }}
{{- with $.CurrentApp }}
{{- $_ := set $ "CurrentIngress" . }}
{{- $ingressClass := include "fl.value" (list $ . .class) | trim }}
{{- $sharedMetadata := include "apps-helpers.generateAnnotations" (list $ .) | fromYaml }}
{{- $userAnnotations := "" }}
{{- with $sharedMetadata.annotations }}
{{- $userAnnotations = toYaml . | trim }}
{{- end }}
{{- $dexAuthEnabled := and .dexAuth (include "fl.isTrue" (list $ . .dexAuth.enabled)) }}
{{- $tlsEnabled := and .tls (include "fl.isTrue" (list $ . .tls.enabled)) }}
{{- $tlsSecret := "" }}
{{- if $tlsEnabled }}
{{- $tlsSecret = include "fl.value" (list $ . .tls.secret_name) }}
{{- end }}
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: {{ .name | quote }}
  {{- if or $ingressClass $userAnnotations $dexAuthEnabled }}
  annotations:
    {{- with $ingressClass }}
    kubernetes.io/ingress.class: {{ . | quote }}
    {{- end }}
    {{- with $userAnnotations }}
    {{- . | nindent 4 }}
    {{- end }}
    {{- if $dexAuthEnabled }}
    {{- with .dexAuth }}
    {{- include "apps-utils.enterScope" (list $ "dexAuth") }}
    {{- $dexNamespace := "" }}
    {{- if kindIs "map" $.Values.werf }}
    {{- $dexNamespace = include "fl.value" (list $ . $.Values.werf.namespace) | trim }}
    {{- end }}
    {{- if empty $dexNamespace }}
    {{- $dexNamespace = $.Release.Namespace }}
    {{- end }}
    nginx.ingress.kubernetes.io/auth-signin: https://$host/dex-authenticator/sign_in
    nginx.ingress.kubernetes.io/auth-url: https://{{ $.CurrentApp.name }}-dex-authenticator.{{ $dexNamespace }}.svc.{{ include "apps-utils.requiredValue" (list $ . "clusterDomain") }}/dex-authenticator/auth
    nginx.ingress.kubernetes.io/auth-response-headers: X-Auth-Request-User,X-Auth-Request-Email,Authorization
    {{- include "apps-utils.leaveScope" $ }}
    {{- end }}
    {{- end }}
  {{- end }}
  labels: {{- include "fl.generateLabels" (list $ . .name) | nindent 4 }}
spec:
  {{- with include "fl.value" (list $ . .ingressClassName) }}
  ingressClassName: {{ include "apps-compat.quotedName" . }}
  {{- end }}
  {{- if $tlsEnabled }}
  tls:
  - secretName: {{ $tlsSecret | default .name | include "apps-compat.quotedName" }}
  {{- end }}
  rules:
  - host: {{ include "fl.valueQuoted" (list $ . .host) }}
    http:
      paths: {{- include "fl.value" (list $ . .paths) | trim | nindent 8 }}
  {{- with include "apps-compat.renderRaw" (list $ . .extraSpec) | trim }}
  {{- . | nindent 2 }}
  {{- end }}
{{- if and $tlsEnabled (not $tlsSecret) }}
{{- include "apps-utils.enterScope" (list $ "tls") }}
{{- include "apps-utils.printPath" $ -}}
{{- include "apps-components.cerificate" (list $ .) }}
{{- include "apps-utils.leaveScope" $ }}
{{- end -}}

{{- if and $dexAuthEnabled (or $tlsEnabled (include "fl.isTrue" (list $ . .dexAuth.createWithoutTLS))) }}
{{- $_ := set . "applicationDomain" .host }}
{{- if .class }}
{{- $_ = set . "applicationIngressClassName" .class }}
{{- else if $tlsEnabled }}
{{- $_ = set . "applicationIngressClassName" (include "apps-utils.requiredValue" (list $ . "ingressClassName")) }}
{{- else if .ingressClassName }}
{{- $_ = set . "applicationIngressClassName" .ingressClassName }}
{{- end }}
{{- if $tlsEnabled }}
{{- $_ = set . "applicationIngressCertificateSecretName" ($tlsSecret | default .name) }}
{{- end }}
---
{{- include "apps-dex-authenticators.render" $ }}
{{- end }}

{{- end }}
{{- end }}
