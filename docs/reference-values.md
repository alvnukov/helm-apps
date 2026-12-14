# Helm Apps Library: Reference по values
<a id="top"></a>

Документ описывает практический референс структуры `values.yaml`.
Он дополняет `docs/library-guide.md` и должен читаться вместе с ним.

Быстрая навигация:
- [Старт docs](README.md)
- [Quick Start](quickstart.md)
- [Decision Guide](decision-guide.md)
- [Handbook](library-guide.md)
- [Cookbook](cookbook.md)
- [Parameter Index](parameter-index.md)

Оглавление:
- [1. Top-level ключи](#1-top-level-ключи)
- [2. global](#2-global)
- [5. containers / initContainers](#5-containers--initcontainers)
- [8. Config files](#8-config-files)
- [9. Service block](#9-service-block)
- [10. Ingress block](#10-ingress-block)
- [11. Autoscaling blocks](#11-autoscaling-blocks)
- [17. Cheat sheet](#param-cheat-sheet)

## 1. Top-level ключи

Поддерживаемые секции:
- `global`
- `apps-stateless`
- `apps-stateful`
- `apps-daemonsets`
- `apps-jobs`
- `apps-cronjobs`
- `apps-services`
- `apps-service-accounts`
- `apps-ingresses`
- `apps-network-policies`
- `apps-configmaps`
- `apps-secrets`
- `apps-pvcs`
- `apps-limit-range`
- `apps-certificates`
- `apps-dex-clients`
- `apps-dex-authenticators`
- `apps-custom-prometheus-rules`
- `apps-grafana-dashboards`
- `apps-kafka-strimzi`
- `apps-infra`
- `apps-k8s-manifests` (generic built-in fallback для arbitrary Kubernetes объектов)
- произвольные custom-группы с `__GroupVars__`

Служебные ключи, которые могут появляться в merged values:
- `helm-apps`

## 2. `global`
<a id="param-global"></a>

Типичные поля:
- `env`: текущее окружение (`dev`, `prod`, `production`, etc.);
- `_includes`: библиотека include-блоков;
- `werfReport`: импортированный build report `werf` для fallback-резолва image в nested/shared charts;
- `release`: декларативное управление версиями приложений;
- `validation.strict`: opt-in strict contract для проверки values;
- `compat.kubeVersion`: целевая версия Kubernetes для выбора API;
- произвольные project-level переменные (`ci_url`, `baseUrl` и т.д.).

Пример:

```yaml
global:
  env: production
  ci_url: example.org
  validation:
    strict: false
    forbidLegacyServiceAccountClusterRole: false
  _includes:
    apps-stateless-defaultApp:
      replicas:
        _default: 2
        production: 4
```

Примечание по `validation.strict`:
- В ветке `1.x` значение по умолчанию — `false` (совместимость).
- Флаг добавлен как контракт для постепенного перехода к более строгой валидации без breaking changes.
- Текущая реализация strict-check покрывает:
  - top-level `apps-*` имена;
  - `apps-network-policies`;
  - built-in workload-секции: `apps-stateless`, `apps-stateful`, `apps-daemonsets`, `apps-jobs`, `apps-cronjobs`;
  - у StatefulSet с `useVolumeClaimTemplatesV2: true` после применения профилей проверяются поля `persistantVolumes` включённых контейнеров и init-контейнеров. Написание `persistentVolumes` вызывает `E_STRICT_UNKNOWN_KEY`, отсутствие `mountPath`, `size` или `storageClass` вызывает `E_REQUIRED_VALUE`.
- На top-level strict-check валидирует только `apps-*` имена:
  - встроенные `apps-*` группы разрешены;
  - custom-группы разрешены через `__GroupVars__.type`;

Дополнительно в `global.validation` доступен experimental opt-in флаг:
- `allowNativeListsInBuiltInListFields: true`
- `forbidLegacyServiceAccountClusterRole: true`
- `validateTplDelimiters: true`

Что делает флаг:
- разрешает native YAML lists в ограниченном наборе встроенных Kubernetes list-полей (`args`, `command`, `ports`, `tolerations` и др.);
- не меняет поведение по умолчанию (по умолчанию контракт с YAML block string остается прежним);
- не меняет merge-семантику include: native lists по-прежнему могут конкатенироваться при `_include`.
- не делает native list полным заменителем YAML block string для templated typed scalars.
  - неизвестная `apps-*` секция без `__GroupVars__` даёт fail.

Практическое ограничение:
- если внутри list-элемента шаблон `{{ ... }}` должен после рендера стать `int` / `bool` / `null`, используйте YAML block string (`|`);
- в native YAML запись вида `containerPort: {{ $.Values.port }}` невалидна;
- запись вида `containerPort: '{{ $.Values.port }}'` валидна как YAML, но после `tpl` остаётся строкой, а не числом.

Пример:

```yaml
ports: |
  - name: http
    containerPort: {{ $.Values.port }}
```

Что делает `forbidLegacyServiceAccountClusterRole`:
- запрещает legacy-путь `serviceAccount.clusterRole` внутри workload app;
- по умолчанию выключен (`false`) для обратной совместимости;
- рекомендуется миграция на `apps-service-accounts`, где RBAC описывается явно и отдельно от workload-конфига.

Примечание по `compat.kubeVersion`:
- задаёт версию кластера, под которую рендерится манифест: выбор group/version
  (`batch/v1` vs `batch/v1beta1` и т.д.) и набор полей, доступных в схеме;
- по умолчанию берётся `.Capabilities.KubeVersion` — то, что сообщает рендерер;
- нужен при оффлайн-рендере: `werf render` без кластера подставляет **1.20**, то
  есть по умолчанию выдаст beta-API, удалённые в 1.25/1.26;
- формат — обычный semver-префикс: `"1.29"` или `"1.29.4"`.

```yaml
global:
  compat:
    kubeVersion: "1.29"
```

Полная таблица порогов: [Kubernetes API compatibility](operations.md#kubernetes-api-compatibility).

Что делает `validateTplDelimiters`:
- включает проверку баланса `{{`/`}}` и запрет `{{{`/`}}}` в строках, проходящих через `fl.value`;
- по умолчанию выключен (`false`) для обратной совместимости с literal-контентом, где `{{ ... }}` — это данные (например dashboards/alerts/templates);
- при включении ошибки рендера будут вида `E_TPL_DELIMITERS` / `E_TPL_BRACES`.

<a id="param-value-references"></a>
### Короткие ссылки `$fl.value{...}`

Синтаксис доступен сразу во всех строках, которые библиотека обрабатывает через `fl.value`:

```yaml
global:
  vars:
    replicas: 3
    registry: registry.example.com

apps-stateless:
  api:
    replicas: '$fl.value{global.vars.replicas}'
    containers:
      main:
        image:
          name: '$fl.value{global.vars.registry}/api'
          staticTag: "1.0"
```

Контракт:
- путь задаётся относительно `.Values`; разрешены dot-сегменты `[A-Za-z0-9_-]+`;
- поддерживаются несколько ссылок, ссылки внутри текста и рекурсивные ссылки;
- целевое значение проходит обычное env-разрешение `fl.value` (exact -> regex -> `_default`);
- `$$fl.value{global.path}` выводит literal `$fl.value{global.path}`;
- отсутствующий путь, неверный синтаксис и цикл дают `E_VALUE_REF_NOT_FOUND`, `E_VALUE_REF_SYNTAX` и `E_VALUE_REF_CYCLE`;
- старые `{{ ... }}`-значения продолжают работать и могут сочетаться с новым синтаксисом;
- поддержка централизована в `fl.value`, поэтому действует также через `fl.valueQuoted`, `fl.valueSingleQuoted` и `apps.value`; custom renderer, обходящий эти helpers, должен вызвать `fl.value` явно.

Значения без нового маркера не меняют поведение. Если нужен literal `$fl.value{...}`, используйте escape `$$fl.value{...}`.

### 2.1 `global.deploy` + `global.releases`
<a id="param-global-deploy"></a>
<a id="param-global-releases"></a>
<a id="example-global-deploy"></a>

`global.deploy` и `global.releases` включают режим декларативных релизов:
- `global.deploy.release`: имя релиза, выбираемое через env-map по `global.env`;
- `global.deploy.enabled`: strict master-switch built-in release logic; если ключ не задан, built-in release logic выключена;
- `global.deploy.autoEnableApps`: автоматически включает app, если для него найдена версия;
- `global.deploy.annotateAllWithRelease`: если `true`, аннотация `helm-apps/release` ставится на все ресурсы текущего деплоя;
- `global.releases`: матрица `релиз -> appKey -> tag/env-map или расширенная запись`.

Связанные app-параметры:
- `versionKey` — ключ приложения в `global.releases.<release>`.
  - параметр опционален;
  - если `versionKey` не задан, библиотека использует `app.name`.
<a id="param-versionkey"></a>

Пример:

```yaml
global:
  env: production
  deploy:
    enabled: true
    autoEnableApps: true
    annotateAllWithRelease: false
    release:
      _default: production-v1
      production: production-v1
      dev: dev-v1
  releases:
    production-v1:
      release-web: "3.19"
    dev-v1:
      release-web: "3.19-dev"

apps-stateless:
  api:
    enabled: false
    versionKey: release-web
    containers:
      main:
        image:
          repository: registry.example/project
          name: alpine
```

В одном релизе можно смешивать короткие и расширенные записи:

```yaml
global:
  releases:
    production-v1:
      release-web: "3.19"
      release-version-only:
        version: "3.19"
      release-custom:
        version: "0.0.1"
        image:
          repository: registry.example/team
          name: stage/custom
```

- scalar или прежний env-map без ключа `version` сохраняет старый путь выбора тега;
- map с ключом `version` является расширенной записью; `version` обязателен и допускает scalar/env-map;
- `image` опционален; `image.repository` и `image.name` опциональны независимо и наследуют container values, если отсутствуют;
- `{version: "3.19"}` и `{version: "3.19", image: {}}` эквивалентны короткой записи `"3.19"`;
- image-поля принимают строки/null либо env-map строк/null; `repository: ""` явно убирает префикс repository, а пустой resolved `name` является ошибкой;
- env-map, regex и tpl/`$fl.value{...}` работают внутри `version`, `image.repository` и `image.name`; image-поля резолвятся в контексте текущего контейнера только при использовании release-derived image;
- `version` зарезервирован на уровне записи приложения: если окружение так называется, его селектор размещается внутри поля `version`;
- неизвестные поля и неверные типы расширенной записи отклоняются схемой и runtime-валидацией; неверная расширенная запись не превращается молча в legacy env-map;
- в примере custom image получается `registry.example/team/stage/custom:0.0.1`; version/tag сохраняется буквально, без добавления `v`;
- overrides являются app-level: они применяются ко всем обычным контейнерам app, использующим release-version ветку. Для независимо закреплённого sidecar задайте его собственный `staticTag`;
- полные image refs/digests не являются новым строковым форматом: короткая строка по-прежнему означает тег.

Исполняемый пример с includes: `tests/contracts/values.release-images.yaml`;
регрессии: `ruby scripts/check-regressions-release.rb`.

Поведение:
- библиотека выставляет `CurrentReleaseVersion` и строковый `CurrentAppVersion` только для app с непустой разрешённой версией в `global.releases.<release>`;
- `helm-apps/release` по умолчанию ставится только для app, найденных в release map;
- при `global.deploy.annotateAllWithRelease=true` `helm-apps/release` ставится всем ресурсам текущего деплоя;
- при `global.deploy.enabled` не задан или равен `false`, built-in release logic полностью отключается: библиотека не резолвит `CurrentReleaseVersion`/`CurrentAppVersion`, не авто-включает app и игнорирует `annotateAllWithRelease`;
- при `global.deploy.autoEnableApps=true` app автоматически включается, когда версия найдена;
- если release entry есть, но после env-resolve версия пустая, app считается не попавшим в release для текущего env;
- если задан `image.repository`, библиотека сама собирает tag-based image как `repository/name:tag`;
- при `image.repository` поле `image.name` должно быть именем образа или suffix path, а не полным image ref;
- если `image.staticTag` не задан, для обычных `containers` используется `CurrentAppVersion`;
- только в этой ветке применяются расширенные image overrides; `staticTag` использует исходные container values, а werf lookup остаётся по исходному `image.name`;
- для `initContainers` release-derived `CurrentAppVersion` не применяется;
- если `CurrentAppVersion` тоже не задан, image резолвится через стандартный путь `Values.werf.image`;
- если `Values.werf.image` тоже не задан, используется последний fallback `Values.global.werfReport.image`;
- в metadata добавляются аннотации:
  - `helm-apps/release`
  - `helm-apps/app-version`

### 2.1.1 `global.werfReport`
<a id="param-global-werf-report"></a>

`global.werfReport` позволяет импортировать результат `werf build report` в values consumer chart.

Минимальный формат:

```yaml
global:
  werfReport:
    image:
      backend: registry.example/project/backend:tag
```

Поведение:
- `global.werfReport.image.<name>` используется только как последний fallback для container image;
- `image.repository` влияет только на image refs, которые библиотека собирает сама из `image.name` + tag; fallback lookup по `werf.image` и `werfReport.image` по-прежнему идет по ключу `image.name`;
- текущий порядок резолва не меняется: `image.staticTag` -> `CurrentAppVersion` -> `Values.werf.image` -> `Values.global.werfReport.image`;
- отсутствие `global`, `werfReport` или `image` не роняет рендер;
- подробный pipeline `werf build report -> jq/zq -> helm -f` вынесен в отдельную страницу: [werf-build-report.md](werf-build-report.md).

### 2.2 `global._includes` + `_include`: примеры merge
<a id="param-global-includes"></a>
<a id="param-include"></a>

Ниже примеры, как библиотека объединяет include-профили.

#### Пример A: Рекурсивный merge вложенных map

```yaml
global:
  _includes:
    base:
      service:
        enabled: true
        headless: false
    net:
      service:
        ports: |
          - name: http
            port: 80

apps-stateless:
  api:
    _include: ["base", "net"]
```

Итог:
- `service.enabled=true`
- `service.headless=false`
- `service.ports` добавлен из `net`

#### Пример B: Приоритет include по порядку

```yaml
global:
  _includes:
    base:
      replicas: 2
    prod:
      replicas: 5

apps-stateless:
  api:
    _include: ["base", "prod"]
```

Итог: `replicas=5`.

#### Пример C: Локальный override сильнее include

```yaml
global:
  _includes:
    base:
      replicas: 2

apps-stateless:
  api:
    _include: ["base"]
    replicas: 3
```

Итог: `replicas=3`.

#### Пример D: Env-map поведение при merge include

```yaml
global:
  _includes:
    base:
      replicas:
        _default: 2
        production: 4
    canary:
      replicas:
        _default: 1
        production: 2

apps-stateless:
  api:
    _include: ["base", "canary"]
```

### 2.3 `_include_from_file` и `_include_files`
<a id="param-include-from-file"></a>
<a id="param-include-files"></a>

Используйте эти ключи, чтобы подключать include-профили из файлов:

```yaml
global:
  _includes:
    _include_from_file: helm-apps-defaults.yaml

apps-stateless:
  api:
    _include_files:
      - defaults.yaml
      - profile-prod.yaml
```

Поведение:
- `_include_from_file` загружает YAML map и мержит его в текущий узел;
- `_include_files` загружает набор файлов как include-профили и добавляет их в `_include`;
- относительные пути считаются от текущего `values.yaml`;
- отсутствующие файлы пропускаются (рекомендуется контролировать это в CI/линт-проверках).

Поведение в результате merge:
- ключ `production` будет взят из `base` (значение `4`);
- `_default` будет взят из `canary` (значение `1`).

Вывод: для env-map обязательно проверяйте финальный рендер в нужном окружении.

Навигация: [Parameter Index](parameter-index.md#core) | [Наверх](#top)

#### Пример E: `_include`-списки конкатенируются

```yaml
global:
  _includes:
    profile-a:
      _include: ["base-a"]
      replicas: 2
    profile-b:
      _include: ["base-b"]

apps-stateless:
  api:
    _include: ["profile-a", "profile-b"]
```

Итоговый include-chain для приложения объединяет `base-a` и `base-b`.

Важно:
- это поведение относится к служебному ключу `_include`;
- обычные списковые параметры библиотеки, как правило, задаются строковым YAML-блоком (`|`), поэтому их merge как native list обычно не применяется.

## 3. Общая форма приложения в `apps-*`

```yaml
apps-stateless:
  app-name:
    _include: ["profile-name"]
    enabled: true
    name: "custom-name"
    werfWeight: -10
    annotations: |
      key: value
    labels: |
      tier: backend
```

Общие поля, которые могут встречаться в большинстве app-типов:
- `_include`
- `enabled`
- `name`
- `werfWeight`
- `versionKey`
- `annotations`
- `labels`

Замечание по `enabled`:
- финальная проверка `enabled` выполняется после `_preRenderGroupHook`, `_preRenderAppHook` и `_preRenderHook`;
- hook может вычислить или изменить `enabled` и другие поля перед рендером;
- если нужен полностью декларативный «данные без кода» режим, hooks и `tpl`-значения для этого не подходят.

Для fallback-импорта arbitrary объектов используйте `apps-k8s-manifests`:
- задайте `apiVersion`, `kind`;
- `metadata`, `spec`, `data`, `stringData`, `binaryData` лучше передавать через YAML block string (`|`);
- неизвестные top-level поля можно передавать напрямую (implicit residual) или через `extraFields`.

Для распространённых standalone RBAC-объектов есть built-in секции:
- `apps-service-accounts` для `ServiceAccount`;
- внутри `apps-service-accounts` можно описывать `roles` и `clusterRoles`, а библиотека автоматически создаст binding'и на этот ServiceAccount;
- остаточные top-level поля поддерживаются через `extraFields`.

Если у `roles.<role>.namespace` задан отдельный namespace, автоматический `RoleBinding` наследует его; namespace ServiceAccount остаётся в `subjects`. Явный `binding.namespace` имеет приоритет. Native списки правил и `binding.subjects` работают также в custom-группах и `childApps`, включая app-ключи с точками.

## 4. Workload app-поля

Актуально для:
- `apps-stateless`
- `apps-stateful`
- `apps-daemonsets`
- `apps-jobs`
- `apps-cronjobs`

### 4.1 Pod/workload common

- `containers`
- `childApps`
- `initContainers`
- `imagePullSecrets`
- `affinity`
- `tolerations`
- `nodeSelector`
- `volumes`
- `serviceAccount`
- `verticalPodAutoscaler`
- `hostUsers` (1.25+)
- `schedulingGates` (1.26+)
- `resourceClaims` (1.31+)

`serviceAccount` создаёт аккаунт и задаёт `serviceAccountName` также для Job и CronJob. `childApps` восстанавливает контекст родительской группы перед рендером следующего app.

Поля с пометкой версии рендерятся только на кластерах этой версии и выше; на
более старых библиотека их убирает. Подробности и полная таблица —
[Kubernetes API compatibility](operations.md#kubernetes-api-compatibility).

### 4.2 `childApps`
<a id="param-childapps"></a>

`childApps` позволяет держать рядом с workload связанные built-in ресурсы, но без неявного merge родителя в child.

Правила:
- поддерживается только у `apps-stateless`, `apps-stateful`, `apps-daemonsets`, `apps-jobs`, `apps-cronjobs`;
- если parent workload не рендерится, весь `childApps` subtree игнорируется;
- если parent workload рендерится, child app дальше живёт по своей обычной семантике;
- child app рендерится из копии своего scope, а в шаблонах доступен `$.ParentApp`;
- поддерживаются только built-in non-workload группы:
  - `apps-certificates`
  - `apps-configmaps`
  - `apps-ingresses`
  - `apps-k8s-manifests`
  - `apps-network-policies`
  - `apps-pvcs`
  - `apps-secrets`
  - `apps-service-accounts`
  - `apps-services`

Пример:

```yaml
apps-stateless:
  api:
    enabled: true
    containers:
      main:
        image:
          name: nginx
          staticTag: "1.27"
    childApps:
      apps-configmaps:
        runtime-config:
          enabled: true
          name: "{{ $.ParentApp.name }}-config"
          data: |
            parentName: {{ $.ParentApp.name | quote }}
      apps-ingresses:
        public:
          enabled: true
          name: "{{ $.ParentApp.name }}"
          host: app.example.com
          paths: |
            - path: /
              pathType: Prefix
              backend:
                service:
                  name: api
                  port:
                    number: 80
```

### 4.3 Stateless/Stateful

Дополнительно:
- `replicas`
- `podDisruptionBudget`
- `service`
- `selector`
- `horizontalPodAutoscaler` (в основном для stateless; у `apps-daemonsets` не поддерживается)

Stateful-specific:
- `service.name` (для headless service),
- `updateStrategy`,
- `persistentVolumeClaimRetentionPolicy` (1.23+),
- `minReadySeconds` (1.22+),
- `ordinals` (1.26+),
- `volumeClaimTemplates`.

Если блока `service` нет, `spec.serviceName` совпадает с именем StatefulSet. Для внешнего Service с другим именем укажите `service.name`. При `service.enabled: false` без имени библиотека оставляет `serviceName` незаданным, в том числе для конфигураций с `extraSpec`.

Для Deployment, StatefulSet и DaemonSet флаг `useConfigChecksumV2: true` на уровне приложения учитывает границы файлов при вычислении `checksum/config`. Это позволяет различать, например, пары содержимого `abc` + `def` и `ab` + `cdef`. По умолчанию сохраняется алгоритм 1.10.1. Включение флага при нескольких управляемых файлах может вызвать однократный rollout.

### 4.3.1 DaemonSets
<a id="param-daemonsets"></a>

`apps-daemonsets` рендерит `apps/v1` `DaemonSet`: по одному Pod'у на каждый подходящий узел.

Слой контейнеров, `childApps`, `service`, `serviceAccount`, `verticalPodAutoscaler` и `podDisruptionBudget` работают так же, как у `apps-stateless`.

DaemonSet-specific:
- `updateStrategy` (вместо `strategy` у Deployment),
- `minReadySeconds`,
- `revisionHistoryLimit`.

Не поддерживаются, потому что их нет в `DaemonSetSpec`:
- `replicas` (число Pod'ов определяется числом узлов),
- `strategy`,
- `progressDeadlineSeconds`,
- `horizontalPodAutoscaler`.

В strict-режиме эти ключи дают `E_STRICT_UNKNOWN_KEY`.

```yaml
apps-daemonsets:
  node-exporter:
    _include: ["apps-daemonsets-defaultDaemonSet"]
    updateStrategy: |
      rollingUpdate:
        maxUnavailable: 1
      type: RollingUpdate
    tolerations: |
      - operator: Exists
    containers:
      main:
        image:
          name: prom/node-exporter
          staticTag: "v1.8.2"
        resources:
          requests:
            mcpu: 100
            memoryMb: 256
          limits:
            mcpu: null
            memoryMb: 256
```

### 4.4 Jobs/CronJobs

Общие job-поля:
- `backoffLimit`
- `activeDeadlineSeconds`
- `restartPolicy`
- `ttlSecondsAfterFinished` (в соответствующем API-блоке)
- `completions`
- `parallelism`
- `manualSelector`
- `completionMode` (1.21+)
- `suspend` (1.21+; у CronJob это отдельное поле без ограничения версии)
- `podFailurePolicy` (1.25+)
- `backoffLimitPerIndex`, `maxFailedIndexes`, `podReplacementPolicy` (1.28+)
- `managedBy`, `successPolicy` (1.30+)

Только cron:
- `schedule`
- `concurrencyPolicy`
- `timeZone` (1.24+)
- `startingDeadlineSeconds`
- `successfulJobsHistoryLimit`
- `failedJobsHistoryLimit`
- `suspend`

## 5. `containers` / `initContainers`
<a id="param-containers"></a>

Форма:

```yaml
containers:
  main:
    enabled: true
    image:
      repository: registry.example/project
      name: app
      staticTag: "1.0.0"
    command: |
      - /bin/app
    args: |
      - --serve
```

Поддерживаемые поля контейнера:
<a id="param-envvars"></a>
<a id="param-sharedenvconfigmaps"></a>
<a id="param-sharedenvsecrets"></a>
<a id="param-secretenvvars"></a>
<a id="param-fromsecretsenvvars"></a>
<a id="param-envyaml"></a>
- `enabled`
- `name`
- `image.repository`
- `image.name`
- `image.staticTag`
- `image.generateSignatureBasedTag`

Примечание:
- если задан `image.repository`, поле `image.name` интерпретируется как suffix path (`app`, `backend/api`), а не как полный image ref.
- `command`
- `args`
- `envVars`
- `envYAML`
- `env`
- `sharedEnvConfigMaps` (список имён ConfigMap из `apps-configmaps`, подключается как `envFrom.configMapRef`)
- `sharedEnvSecrets` (список имён Secret из `apps-secrets`, подключается как `envFrom.secretRef`)
- `envFrom`
- `secretEnvVars`
- `fromSecretsEnvVars`
- `resources`
- `lifecycle`
- `livenessProbe`
- `readinessProbe`
- `startupProbe`
- `securityContext`
- `volumeMounts`
- `volumes`
- `ports`
- `configFiles`
- `configFilesYAML`
- `secretConfigFiles`
- `persistantVolumes`
- `resizePolicy` (1.27+, in-place resize)
- `restartPolicy` (1.28+, native sidecar; имеет смысл только у `initContainers`)

В `apps-stateful` каждый ключ в `persistantVolumes` контейнера или initContainer добавляет один элемент в `spec.volumeClaimTemplates` и соответствующий `volumeMount`. Можно указать несколько томов с разными `mountPath`. Явные `volumeClaimTemplates` идут первыми, для них задайте `volumeMounts` вручную.

Для нескольких PVC достаточно прежнего синтаксиса. По умолчанию сохраняются правила 1.10.1. Задавайте `mountPath` обычной строкой и `accessModes` списком внутри строки YAML. Значение `storageClass: ""` даёт `null` в манифесте, а `storageClass: '""'` даёт пустую строку.

Флаг `apps-stateful.<app>.useVolumeClaimTemplatesV2: true` меняет только автоматически создаваемые шаблоны PVC у выбранного приложения.

- `mountPath` разрешается с учётом окружения и шаблонов. Полученный путь используется в имени PVC и в монтировании.
- `storageClass: ""` запрещает выбор StorageClass по умолчанию. При `null` поле `storageClassName` пропускается. Передавайте имя без дополнительных кавычек внутри строки.
- Для нативного списка `accessModes` нужен также `global.validation.allowNativeListsInBuiltInListFields: true`. По умолчанию используется `ReadWriteOnce`.

**Перед включением V2** сравните `spec.volumeClaimTemplates` с текущим StatefulSet. Изменённые шаблоны PVC нельзя применить обычным обновлением. Если они отличаются, сохраните прежний режим до отдельной миграции.

Для `volumes`, `volumeMounts`, `volumeClaimTemplates`, `env` и `envFrom` можно использовать строку YAML со списком через дефисы или в квадратных скобках. При объединении с автоматически созданными элементами строка `"[]"` не добавляет элементов.

`volumes` включённого контейнера или initContainer добавляются в Pod вместе с workload-level `volumes` и автоматически создаваемыми config/secret volumes. Имена должны быть уникальны; конфликт даёт `E_VOLUME_NAME_CONFLICT`.

`alwaysRestart: true` работает и без предварительно заданного `envVars`. Если `envVars` и `envYAML` задают одно имя, локальное scalar-значение `envVars` имеет приоритет; для env-map сохраняется рекурсивное объединение.

### 5.0 `envVars`
<a id="param-envvars-usage"></a>

Назначение:
- задать явные env-переменные контейнера как map (`NAME: value`);
- использовать env-map (`_default`/env/regex) для переключения значений по окружению.

Формат:

```yaml
envVars:
  LOG_LEVEL: info
  APP_MODE:
    _default: safe
    production: fast
```

Важно:
- `envVars` работает на уровне контейнера (`containers.*` / `initContainers.*`);
- при конфликте имен явные `env` значения имеют приоритет над значениями из `envFrom`.

### 5.0.1 `secretEnvVars`

`secretEnvVars` создаёт managed Secret и подключает его через `envFrom.secretRef`.

```yaml
secretEnvVars:
  PASSWORD: super-secret
  __annotations__:
    example.com/managed-secret: "true"
```

Контракт:
- `__annotations__` добавляет metadata annotations только в generated Secret и не попадает в `Secret.data`;
- для hook Job generated Secret наследует hook-аннотации Job, но `helm.sh/hook-delete-policy: hook-succeeded` заменяется на `before-hook-creation`, чтобы Secret не удалился до старта Pod.
- resolved данные managed Secret входят в `checksum/config`, поэтому изменение `secretEnvVars` меняет Pod template и запускает rollout. Изменение только `__annotations__` checksum не меняет. Внешние Secret/ConfigMap сами по себе этим механизмом не отслеживаются.

### 5.0.2 `fromSecretsEnvVars`

`fromSecretsEnvVars` подключает отдельные ключи существующего Secret как env-переменные. Имя ключа Secret поддерживает стандартный env-map:

```yaml
fromSecretsEnvVars:
  external-runtime:
    API_TOKEN:
      _default: api_token
      production: api_token_production
      "^stage-.*$": api_token_stage
```

Выбор выполняется в порядке: точное окружение, regex, `_default`. Если значение не разрешилось, соответствующая env-переменная не рендерится.

### 5.1 `sharedEnvSecrets`

Назначение:
- подключить один или несколько общих Secret в env контейнера через `envFrom`;
- избежать дублирования `envFrom` между приложениями.

Формат:

```yaml
sharedEnvSecrets:
  - common-runtime
  - platform-observability
```

Типы значений:
- элемент списка: `string`;
- также поддерживается env-map со строковыми значениями (для env-aware выбора имени Secret).

Пример env-map:

```yaml
sharedEnvSecrets:
  - _default: common-runtime
    production: common-runtime-prod
```

Важно:
- `sharedEnvSecrets` указывается только на уровне контейнера (`containers.*` / `initContainers.*`);
- Secret может быть как из текущего релиза, так и внешним (из другого релиза/namespace), если имя известно.

### 5.2 `sharedEnvConfigMaps`

Назначение:
- подключить один или несколько общих ConfigMap в env контейнера через `envFrom`;
- избежать дублирования `envFrom` между приложениями.

Формат:

```yaml
sharedEnvConfigMaps:
  - common-runtime-cm
  - platform-observability-cm
```

Типы значений:
- элемент списка: `string`;
- также поддерживается env-map со строковыми значениями (для env-aware выбора имени ConfigMap).

Пример env-map:

```yaml
sharedEnvConfigMaps:
  - _default: common-runtime-cm
    production: common-runtime-cm-prod
```

Важно:
- `sharedEnvConfigMaps` указывается только на уровне контейнера (`containers.*` / `initContainers.*`);
- ConfigMap может быть как из текущего релиза, так и внешним (из другого релиза/namespace), если имя известно.

Порядок объединения `envFrom`-источников (низкий -> высокий приоритет):
- `sharedEnvConfigMaps`
- `sharedEnvSecrets`
- `envFrom`
- auto-secret из `secretEnvVars`

Это сохраняет прежнее поведение старых опций (`envFrom -> secretEnvVars`) и добавляет `sharedEnvConfigMaps`/`sharedEnvSecrets` как базовый слой.

Навигация: [Parameter Index](parameter-index.md#containers-envconfig) | [Наверх](#top)

## 6. Env-паттерн
<a id="param-global-env"></a>

Любое поле, поддерживающее env-map:

```yaml
field:
  _default: value
  production: value2
  "^prod-.*$": value3
```

Используйте:
- `_default` для базового значения;
- явный env-ключ для таргет окружения;
- regex только когда реально нужен паттерн.
- окружение задавайте на стадии рендера/деплоя: `werf.env` или `global.env`.
- для автоматической маркировки ресурсов окружением включите `global.labels.addEnv: true`.

Если окружение не задано, рендер завершится ошибкой `E_ENV_REQUIRED`.

## 7. Ресурсы контейнера
<a id="param-resources"></a>

Форма:

```yaml
resources:
  requests:
    mcpu: 100
    memoryMb: 256
    ephemeralStorageMb: 100
  limits:
    mcpu: 500
    memoryMb: 512
```

Поддержка env-map также применима к этим полям.

## 8. Config files
<a id="param-configfiles"></a>
<a id="param-configfilesyaml"></a>
<a id="param-secretconfigfiles"></a>

### 8.1 `configFiles`

При подключении существующего ConfigMap через `name` без `content` имя поддерживает env-map и `tpl`. То же правило действует для `configFilesYAML` и существующего Secret в `secretConfigFiles`.

```yaml
configFiles:
  app.yaml:
    mountPath: /etc/app/app.yaml
    content: |
      key: value
    __annotations__:
      example.com/managed-config: "true"
```

### 8.2 `configFilesYAML`

```yaml
configFilesYAML:
  app.yaml:
    mountPath: /etc/app/app.yaml
    content:
      key:
        _default: value
        production: prod-value
    __annotations__:
      example.com/managed-config-yaml: "true"
```

Контракт для list-значений в `content`:
- list считается атомарным значением (не мержится по индексам);
- env-map для list работает на уровне ключа (`exact env -> regex -> _default`);
- при `_include`-merge list наследуется только если ключ отсутствует в более приоритетном слое;
- если ключ уже определен в более приоритетном слое, list заменяется целиком (без конкатенации).

### 8.3 `secretConfigFiles`

```yaml
secretConfigFiles:
  token.txt:
    mountPath: /etc/secret/token.txt
    content: super-secret
    __annotations__:
      example.com/managed-secret-file: "true"
```

Контракт:
- для каждого файла должен быть задан `content` (создать Secret в библиотеке) или `name` (смонтировать существующий Secret);
- `annotations` или `__annotations__` добавляют metadata annotations только в generated ConfigMap/Secret;
- для hook Job generated ConfigMap/Secret наследуют hook-аннотации Job, но `helm.sh/hook-delete-policy: hook-succeeded` заменяется на `before-hook-creation`, чтобы ресурс не удалился до старта Pod;
- при отсутствии обоих значений рендер падает с явной ошибкой конфигурации.

Навигация: [Parameter Index](parameter-index.md#containers-envconfig) | [Наверх](#top)

## 9. Service block
<a id="param-service"></a>

Используется:
- как nested `service` у workload;
- как отдельный объект в `apps-services`.

При отсутствии `ports` или подходящей ветки окружения вложенный Service не создаётся. Для headless Service без портов задайте `enabled: true`, `headless: true` и явный пустой список в строке `ports: "[]"`.

Типовые поля:
- `enabled`
- `name`
- `ports`
- `selector`
- `type`
- `clusterIP`
- `sessionAffinity`
- `annotations`
- `ipFamilies`, `ipFamilyPolicy`, `clusterIPs`, `allocateLoadBalancerNodePorts` (1.20+)
- `internalTrafficPolicy`, `loadBalancerClass` (1.21+)
- `trafficDistribution` (1.30+)

Навигация: [Parameter Index](parameter-index.md#workload) | [Наверх](#top)

## 10. Ingress block
<a id="param-ingress"></a>

`apps-ingresses.<name>`:
- `class`
- `ingressClassName`
- `host`
- `paths`
- `annotations`
- `tls.enabled`
- `tls.secret_name`
- `dexAuth`

Задавайте `ingressClassName`, `tls.secret_name` и имя Certificate строками. Значения вроде `"on"` и `"123"` сохраняют строковый тип. Старые шаблоны с `| quote` или `| squote` продолжают работать.

`dexAuth` поля:
- `enabled`
- `clusterDomain`
- `createWithoutTLS`

`dexAuth.enabled: true` включает аннотации Ingress. При включённом TLS создаётся связанный DexAuthenticator со ссылкой на Secret сертификата. Без TLS по умолчанию используется внешний аутентификатор. Чтобы создать DexAuthenticator без TLS, укажите `dexAuth.createWithoutTLS: true`. В auth URL namespace берётся из `werf.namespace`, если он задан, иначе из `.Release.Namespace`. Ingress и Certificate получают общие аннотации библиотеки, включая release-аннотации при `global.deploy.annotateAllWithRelease`.

Навигация: [Parameter Index](parameter-index.md#networking-and-scaling) | [Наверх](#top)

## 11. Autoscaling blocks
<a id="param-vpa"></a>
<a id="param-hpa"></a>

### 11.1 `verticalPodAutoscaler`

- `enabled`
- `updateMode`
- `resourcePolicy`

### 11.2 `horizontalPodAutoscaler`

- `enabled`
- `minReplicas`
- `maxReplicas`
- `behavior`
- `metrics`
- `customMetricResources`
<a id="param-hpa-metrics"></a>

`customMetricResources.<name>`:
- `enabled`
- `kind`
- `name` (optional)
- `query`

Навигация: [Parameter Index](parameter-index.md#networking-and-scaling) | [Наверх](#top)

## 12. `podDisruptionBudget`
<a id="param-pdb"></a>

Поля:
- `enabled`
- `maxUnavailable`
- `minAvailable`
- `unhealthyPodEvictionPolicy` (1.26+)

## 13. `serviceAccount`
<a id="param-serviceaccount"></a>

Поля:
- `enabled`
- `name`
- `clusterRole` (legacy, по умолчанию запрещен)

`clusterRole`:
- `name`
- `rules`

Примечание:
- `serviceAccount.clusterRole` считается legacy-путём, но по умолчанию остаётся рабочим для обратной совместимости;
- при `global.validation.forbidLegacyServiceAccountClusterRole=true` библиотека выдаёт ошибку;
- рекомендуемый путь для нового кода: `apps-service-accounts`.

Навигация: [Parameter Index](parameter-index.md#workload) | [Наверх](#top)

<a id="param-apps-sections"></a>
## 14. Прочие `apps-*` секции

### 14.1 `apps-configmaps`
<a id="param-apps-configmaps"></a>

Поля app:
- `data`
- `binaryData`
- `envVars`

Часто используется как источник для `sharedEnvConfigMaps` в контейнерах.

### 14.2 `apps-secrets`
<a id="param-apps-secrets"></a>

Поля app:
- `type`
- `data`
- `envVars`

В карте файлов `data` ключ задаёт имя файла, а библиотека кодирует содержимое в base64 и добавляет `envVars`. При совпадении ключей файл имеет приоритет. В строке `data: |` укажите готовую YAML-карту со значениями в base64. Непустая готовая карта по умолчанию полностью определяет Secret.data, шаблоны из `envVars` не вычисляются.

Флаг `apps-secrets.<name>.mergeEnvVarsIntoData: true` добавляет `envVars` и к готовой карте. При этом некорректный формат карты вызывает `E_SECRET_DATA`, а повтор ключа между источниками — `E_SECRET_DATA_CONFLICT`.

Для переключения готовой карты по окружениям задайте `data._default`. Пустая выбранная ветка оставляет только `envVars`.

Без `_default` при совпадении имени файла с окружением готовая карта base64 имеет приоритет. Если выбран обычный текст, а соседняя ветка содержит карту base64 или шаблон, рендер останавливается с `E_SECRET_DATA_AMBIGUOUS`. Для такого набора файлов укажите явно закодированное содержимое через `data: |`.

### 14.3 `apps-pvcs`

Поля app:
- `storageClassName`
- `accessModes`
- `resources`

### 14.4 `apps-limit-range`

Поля app:
- `limits`

### 14.5 `apps-certificates`

Поля app:
- `name` (optional override)
- `clusterIssuer`
- `host`
- `hosts`

### 14.6 `apps-dex-clients`

Поля app:
- `redirectURIs` (required для включенного ресурса)

### 14.7 `apps-dex-authenticators`

Поля app:
- `applicationDomain`
- `applicationIngressClassName`
- `applicationIngressCertificateSecretName`
- `allowedGroups`
- `sendAuthorizationHeader`
- `whitelistSourceRanges`
- `nodeSelector`
- `tolerations`

### 14.8 `apps-custom-prometheus-rules`

Поля app:
- `groups`

Глубже:
- `groups.<group>.alerts.<alert>.isTemplate`
- `groups.<group>.alerts.<alert>.content`

### 14.9 `apps-grafana-dashboards`

Поля app:
- `folder`

Dashboard definition читается из `dashboards/<name>.json`.

### 14.10 `apps-kafka-strimzi`

Поля app (основные):
- `kafka`
- `zookeeper`
- `entityOperator`
- `exporter`
- `topics`

Эта секция специализирована под Strimzi и обычно выносится в отдельный infra/service chart.

### 14.11 `apps-infra`

Содержит:
- `node-users`
- `node-groups`

`node-users.<name>`:
- `enabled`
- `uid` (required)
- `passwordHash`
- `sshPublicKey`
- `sshPublicKeys`
- `extraGroups`
- `nodeGroups`
- `isSudoer`
- `annotations`
- `labels`

### 14.12 `apps-network-policies`
<a id="param-apps-network-policies"></a>

Поддерживаемые реализации через `type`:
- `kubernetes` -> `apiVersion: networking.k8s.io/v1`, `kind: NetworkPolicy`
- `cilium` -> `apiVersion: cilium.io/v2`, `kind: CiliumNetworkPolicy`
- `calico` -> `apiVersion: projectcalico.org/v3`, `kind: NetworkPolicy`

Полный `spec` заменяет сборку provider-specific полей и принимает YAML block string, native map или env-map. Это исключение для map; native списки внутри `spec` по-прежнему подчиняются общей политике списков. Например, `spec: {podSelector: {}}` сохраняет пустой selector, а не подставляет app-label.

Общие поля app:
- `enabled`
- `name`
- `type`
- `annotations`
- `labels`
- `extraSpec`

Поля для `kubernetes`:
- `podSelector`
- `policyTypes`
- `ingress`
- `egress`

Поля для `cilium`:
- `endpointSelector`
- `ingress`
- `egress`
- `ingressDeny`
- `egressDeny`

Поля для `calico`:
- `selector`
- `types`
- `ingress`
- `egress`

Пример:

```yaml
apps-network-policies:
  allow-web-k8s:
    enabled: true
    type: kubernetes
    podSelector: |
      matchLabels:
        app: web
    ingress: |
      - from:
          - namespaceSelector: {}
  allow-web-cilium:
    enabled: true
    type: cilium
    endpointSelector: |
      matchLabels:
        app: web
    ingress: |
      - fromEndpoints:
          - matchLabels:
              app: api
  allow-web-calico:
    enabled: true
    type: calico
    selector: "app == 'web'"
    types: |
      - Ingress
    ingress: |
      - action: Allow
        source:
          selector: "app == 'api'"
```

<a id="param-custom-groups"></a>
## 15. Custom-группы

Форма:

```yaml
group-name:
  __GroupVars__:
    type: apps-stateless
    enabled: true
    _preRenderGroupHook: |
      {{/* hook */}}
    _preRenderAppHook: |
      {{/* hook */}}
  app-a:
    _include: ["apps-stateless-defaultApp"]
```

Важные поля `__GroupVars__`:
- `type` (required, может быть как строкой, так и env-map через `global.env`)
- `enabled`
- `_include`
- `_preRenderGroupHook`
- `_preRenderAppHook`

Порядок выполнения:
- `_preRenderGroupHook` / `_preRenderAppHook` / `_preRenderHook` исполняются до финальной проверки `enabled`;
- hook может включить/выключить app, клонировать app или изменить его поля перед рендером.

### 15.1 Custom renderer через `__GroupVars__.type`

`type` может указывать не только на встроенный `apps-*` рендерер, но и на пользовательский.

Контракт:
1. В values:
   - `__GroupVars__.type: my-custom-type`
2. В шаблонах chart приложения:
   - `define "my-custom-type.render"`
3. Библиотека передает стандартный контекст (`$`, `$.CurrentApp`, `$.CurrentGroupVars`, `$.Values`).

Важно: любые поля app из `group.<app>.*` доступны в custom renderer через `$.CurrentApp.*`.

Полный набор полезных переменных в custom renderer:
- `$` (root context),
- `$.Values`,
- `$.CurrentApp`,
- `$.CurrentGroupVars`,
- `$.CurrentGroup`,
- `$.CurrentPath`,
- `$.Release`,
- `$.Capabilities`,
- `$.Files`.

Пример с явным пробросом app-полей в `$.CurrentApp`:

```yaml
custom-services:
  __GroupVars__:
    type: custom-services
  service-a:
    enabled: true
    host:
      ip: service-a.example.local
      port: 8080
    extraLabels:
      app.kubernetes.io/part-of: platform
```

```yaml
{{- define "custom-services.render" -}}
{{- $ := . -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $.CurrentApp.name | quote }}
  labels:
    app.kubernetes.io/name: {{ $.CurrentApp.name | quote }}
    app.kubernetes.io/enabled: {{ printf "%v" $.CurrentApp.enabled | quote }}
{{- with $.CurrentApp.extraLabels }}
{{ toYaml . | indent 4 }}
{{- end }}
data:
  kind: "custom-services"
  host: {{ printf "%v:%v" $.CurrentApp.host.ip $.CurrentApp.host.port | quote }}
{{- end -}}
```

## 16. Полезные ссылки

- Общая концепция: [docs/library-guide.md](library-guide.md)
- Практические рецепты: [docs/cookbook.md](cookbook.md)
- Индекс параметров: [docs/parameter-index.md](parameter-index.md)
- Рабочие примеры: [tests/.helm/values.yaml](../tests/.helm/values.yaml)
- JSON Schema: [tests/.helm/values.schema.json](../tests/.helm/values.schema.json)

<a id="param-cheat-sheet"></a>
## 17. Тип поля -> поведение рендера (cheat sheet)

Ниже быстрый справочник по самым частым типам полей.

| Поле/группа | Ожидаемый тип в values | Как используется при рендере |
|---|---|---|
| `_include` | `array[string]` | Конкатенируется между include-профилями, затем применяется merge.
| `global.env` | `string` | Выбирает env-значение из map (`_default`, `production`, regex).
| `global.labels.addEnv` | `bool` или env-map bool | Если `true`, добавляет label `app.kubernetes.io/environment=<current env>` в metadata labels рендеримых сущностей.
| `replicas`, `enabled`, `werfWeight`, `priorityClassName` | scalar или env-map scalar | Резолвится через `fl.value` как скаляр.
| `envVars.<KEY>` / `secretEnvVars.<KEY>` | scalar или env-map scalar | Рендерится как env var value.
| `sharedEnvConfigMaps[]` | `string` или env-map string | Преобразуется в `envFrom.configMapRef.name` на уровне контейнера.
| `sharedEnvSecrets[]` | `string` или env-map string | Преобразуется в `envFrom.secretRef.name` на уровне контейнера.
| `command`, `args`, `ports`, `envFrom`, `affinity`, `tolerations`, `nodeSelector`, `volumes`, `paths`, `rules`, `resourcePolicy` | string или env-map string | Обычно передаются как YAML block string (`|`) и вставляются в манифест.
| `horizontalPodAutoscaler.metrics` | string или object | Поддерживает 2 режима: raw YAML строка или map-конфиг метрик.
| `configFiles.<name>.content` | string (обычно) | Контент ConfigMap/файла.
| `configFilesYAML.<name>.content` | object | Рекурсивно обрабатывается как YAML-дерево (с `_default` в узлах).
| `apps-*.<app>.data` / `binaryData` (ConfigMap/Secret) | string или object | Для ConfigMap/Secret может быть raw YAML string или map.

Практика:
- если поле описано как Kubernetes-блок, используйте YAML строку (`|`);
- native YAML list в values запрещены, кроме явно разрешенных путей (`_include`, `_include_files`, `*.containers.*.sharedEnvConfigMaps`, `*.initContainers.*.sharedEnvConfigMaps`, `*.containers.*.sharedEnvSecrets`, `*.initContainers.*.sharedEnvSecrets` и т.д.) и experimental opt-in режима `global.validation.allowNativeListsInBuiltInListFields=true` для части built-in list-полей;
- для env-значений используйте scalar/env-map;
- итог всегда проверяйте через `helm template ... --set global.env=<env>`.

Навигация: [Parameter Index](parameter-index.md) | [Наверх](#top)
