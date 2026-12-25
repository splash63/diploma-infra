# Дипломный проект DevOps · Yandex Cloud

[Задание Нетологии](https://github.com/netology-code/devops-diplom-yandexcloud) · [Инфраструктура](https://github.com/splash63/diploma-infra) · [Приложение](https://github.com/splash63/diploma-app) · [Docker Hub](https://hub.docker.com/r/splash63/diploma-app/tags)

Terraform создаёт сеть и управляемый кластер Kubernetes в Yandex Cloud. В кластере работают три реплики веб-приложения и система мониторинга. GitHub Actions применяет изменения инфраструктуры при обновлении ветки `main` и выпускает новую версию приложения при публикации Git-тега.

## Результаты проверки 25 декабря 2026 года

| Компонент | Результат | Где проверить |
|---|---|---|
| Веб-приложение | Nginx вернул HTTP 200 | [46.21.247.169](http://46.21.247.169/) |
| Grafana | На дашборде кластера видны метрики CPU и памяти | [51.250.2.102](http://51.250.2.102/login) |
| Kubernetes | Три рабочих узла в состоянии Ready в трёх зонах | [Конфигурация кластера](infra/kubernetes.tf) |
| Доставка приложения | Версия `v1.0.1`, готовы 3 из 3 реплик | [Журнал деплоя](https://github.com/splash63/diploma-app/actions/runs/51805597727/job/160166090992) |
| Terraform | Обновлено значение `bastion_ip` в состоянии, облачные ресурсы не изменились | [Запуск Terraform](https://github.com/splash63/diploma-infra/actions/runs/51812389563) |


## 1. Облачная инфраструктура

[Bootstrap](bootstrap/main.tf) создаёт сервисный аккаунт Terraform и закрытый бакет Object Storage с версионированием. Состояние bootstrap хранится локально. [Основная конфигурация](infra/main.tf) использует S3 backend с ключом `diploma/infra.tfstate` и блокировкой через `use_lockfile`. Права для [Kubernetes](bootstrap/kubernetes-iam.tf) и [бастиона](bootstrap/bastion-iam.tf) назначаются отдельно.

[Сеть diploma-vpc](infra/network.tf) содержит четыре подсети. При создании рабочих узлов Yandex Cloud запретил выделять новые ресурсы в зоне `ru-central1-b`. Подсеть сохранена, третья группа узлов размещена в зоне `ru-central1-e`.

| Зона | Подсеть | Размещение |
|---|---|---|
| ru-central1-a | 192.168.10.0/24 | Мастер, бастион, один рабочий узел |
| ru-central1-b | 192.168.11.0/24 | Без рабочих узлов |
| ru-central1-d | 192.168.12.0/24 | Один рабочий узел |
| ru-central1-e | 192.168.13.0/24 | Один рабочий узел |

## 2. Managed Service for Kubernetes

Для экономии бюджета мастер работает в одной зоне с одним экземпляром etcd (`etcd_cluster_size = 1`). При недоступности этой зоны резервного мастера нет. Рабочие узлы распределены по трём зонам. Каждая группа содержит одну прерываемую ВМ с 2 vCPU, долей CPU 50 %, 4 ГБ памяти и сетевым SSD на 64 ГБ.

Из локальной сети не завершалось TLS-соединение с публичным API. Для управления из WSL используется SSH-туннель через промежуточный сервер и [бастион](infra/bastion.tf) к внутреннему API. Локальный адрес туннеля — `127.0.0.1:26443`. Для проверки сертификата указан внутренний IP мастера. После перезапуска бастиона его динамический публичный IP может измениться.

![Три узла Ready в зонах a, d, e и системные поды](screenshots/01-kubectl.png)

<details>
<summary>Рабочие узлы в консоли Yandex Cloud</summary>

![Состояние и зоны рабочих узлов в консоли](screenshots/02-workers.png)

</details>

## 3. Приложение и публикация

[Dockerfile](https://github.com/splash63/diploma-app/blob/main/Dockerfile) собирает образ на базе Nginx Alpine и добавляет [конфигурацию Nginx](https://github.com/splash63/diploma-app/blob/main/nginx.conf) и [статическую страницу](https://github.com/splash63/diploma-app/blob/main/site/index.html).

[Deployment](kubernetes/application/deployment.yaml) запускает три реплики в [namespace diploma](kubernetes/application/namespace.yaml). Ограничение `topologySpreadConstraints` распределяет поды по зонам. Пробы готовности и работоспособности обращаются к `/healthz`.

```mermaid
flowchart TD
    U[Пользователь] --> A[Балансировщик приложения HTTP 80]
    U --> G[Балансировщик Grafana HTTP 80]
    A --> S[NodePort 30080]
    S --> P[Три реплики Nginx]
    G --> N[NodePort 30081]
    N --> F[Grafana 3000]
    F --> M[Prometheus]
    M --> E[Node Exporter и kube-state-metrics]
```

[Сервис приложения](kubernetes/application/service.yaml) и [сервис Grafana](kubernetes/monitoring/grafana-lb.yaml) имеют тип `LoadBalancer`. Для обоих балансировщиков используется общая целевая группа из трёх рабочих узлов.

<details>
<summary>Проверка размещения реплик и внешнего доступа</summary>

![Реплики на трёх узлах и сервис LoadBalancer](screenshots/03-app.png)

![Публичные адреса двух балансировщиков](screenshots/04-balancers.png)

![Ответ Grafana и проверка /healthz приложения](screenshots/05-http.png)

</details>

## 4. Мониторинг

В namespace `monitoring` установлен Helm-релиз `monitoring` из чарта `kube-prometheus-stack` версии `96.9.5`. [Настройки Helm](kubernetes/monitoring/values.yaml) задают хранение метрик Prometheus в течение 12 часов. Node Exporter собирает метрики узлов, kube-state-metrics отслеживает состояние объектов Kubernetes, Alertmanager обрабатывает оповещения. Анонимный вход в Grafana отключён.

На снимке дашборда **Kubernetes / Compute Resources / Cluster** нагрузка на CPU составляет 2,05 %, использование памяти — 23 %. Метрики сняты после установки мониторинга, до запуска приложения.

![Метрики CPU и памяти кластера в Grafana](screenshots/06-grafana.png)

<details>
<summary>Компоненты мониторинга и детализация по узлам</summary>

![Поды и сервисы monitoring](screenshots/07-monitoring.png)

![Потребление CPU подами выбранного узла](screenshots/08-pods.png)

![Загрузка узла и использование памяти по данным Node Exporter](screenshots/09-node.png)

</details>

 В Explore с источником Prometheus запрос ниже показывает число готовых узлов. При проверке трёх работающих узлов ожидается значение 3.

Для входа через защищённое соединение с API можно использовать локальный порт и открыть [Grafana на localhost](http://127.0.0.1:3000/).

```bash
kubectl --context diploma-k8s -n monitoring port-forward svc/monitoring-grafana 3000:80
```

## 5. Автоматизация Terraform

[Workflow инфраструктуры](.github/workflows/terraform-ci.yml) запускается при каждом push в `main`. Окружение GitHub Actions `infrastructure` ограничено этой веткой. В нём настроены секреты `YC_SA_KEY_JSON`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `STATE_BUCKET`, `TF_VARS` и `BASTION_PUBLIC_KEY`.

1. Runner устанавливает Terraform 1.15.7 и восстанавливает входные файлы из секретов.
2. Terraform подключается к S3, проверяет конфигурацию и сверяет ID существующего кластера с ожидаемым.
3. Workflow сохраняет план и останавливается, если в плане есть удаление или замена ресурса.
4. Terraform применяет проверенный план. Временные файлы удаляются.

При [первом запуске](https://github.com/splash63/diploma-infra/actions/runs/51812389563) Terraform сохранил новый публичный IP бастиона после перезапуска ВМ. Итог шага **Apply saved plan** приведён ниже.

```text
Apply complete! Resources: 0 added, 0 changed, 0 destroyed.
```

![Успешные шаги Terraform от инициализации до Apply и очистки](screenshots/10-terraform.png)

[Полный журнал задачи terraform](https://github.com/splash63/diploma-infra/actions/runs/51812389563/job/160180183849)

## 6. CI/CD приложения

[Workflow приложения](https://github.com/splash63/diploma-app/blob/main/.github/workflows/ci.yml) собирает Docker-образ, проверяет конфигурацию Nginx и запускает HTTP-тест контейнера. При push образ публикуется в Docker Hub с тегом по SHA коммита. При push тега образ получает также версию релиза, после чего запускается задача deploy.

GitHub Actions подключается к промежуточному серверу под пользователем `diploma-deploy`. [Скрипт деплоя](kubernetes/cd/deploy.sh) меняет образ и проверяет готовность реплик. [Роль Kubernetes](kubernetes/cd/rbac.yaml) даёт права `get` и `patch` только для Deployment `diploma-app` в namespace `diploma`.

[Релиз v1.0.1](https://github.com/splash63/diploma-app/actions/runs/51805597727) обновил приложение со стартовой версии `v1.0.0`. В журнале успешной попытки зафиксирована готовность трёх реплик.

```text
deployment.apps/diploma-app image updated
Ready 3/3: docker.io/splash63/diploma-app:v1.0.1
```

![Шаг deploy подтвердил готовность трёх реплик версии v1.0.1](screenshots/11-deploy.png)

<details>
<summary>Проверка релиза от Git-тега до ответа веб-сервера</summary>

![Успешные задачи publish и deploy](screenshots/12-workflow.png)

![Образ v1.0.1 и история двух ревизий Deployment](screenshots/13-rollout.png)

![В HTML-ответе с внешнего IP приложения указана версия v1.0.1](screenshots/14-response.png)

</details>

Повторное применение исходного Deployment вернёт стартовую версию. Для проверки действующего релиза достаточно команд чтения.

```bash
kubectl --context diploma-k8s -n diploma get deployment diploma-app -o wide
kubectl --context diploma-k8s -n diploma get pods -o wide
kubectl --context diploma-k8s -n diploma rollout history deployment/diploma-app
kubectl --context diploma-k8s -n diploma get svc
helm list --kube-context diploma-k8s -n monitoring
```

[Скрипт настройки CD](kubernetes/cd/setup.sh) запрашивает токен на 24 часа. Перед повторной демонстрацией нужно проверить доступ и при истечении токена повторить настройку в исходном окружении. Для новой установки требуется заменить привязки к конкретному кластеру, адресу API и промежуточному серверу. Секреты приложения для публикации — `DOCKERHUB_TOKEN`, для выпуска через окружение `diploma` — `DEPLOY_KEY` и `DEPLOY_HOST_KEY`.

## 7. Развёртывание с нуля

<details>
<summary>Порядок первого запуска в новом каталоге Yandex Cloud</summary>

Нужны настроенный профиль yc с правами на создание сервисных аккаунтов и назначение ролей, Terraform, jq, kubectl, Helm и публичный ключ SSH в `~/.ssh/diploma_bastion.pub`. Команды выполняются из корня проекта в Bash. Создание ресурсов тарифицируется.

```bash
export TF_VAR_folder_id="$(yc config get folder-id)"
export YC_TOKEN="$(yc iam create-token)"
terraform -chdir=bootstrap init
terraform -chdir=bootstrap plan -out=bootstrap.tfplan
terraform -chdir=bootstrap apply bootstrap.tfplan

umask 077
mkdir -p .local
SA="$(terraform -chdir=bootstrap output -raw terraform_service_account_id)"
yc iam key create --service-account-id "$SA" --output .local/terraform-sa.json
yc iam access-key create --service-account-id "$SA" --format json > .local/terraform-s3.json

unset YC_TOKEN AWS_SESSION_TOKEN
export YC_SERVICE_ACCOUNT_KEY_FILE="$PWD/.local/terraform-sa.json"
export AWS_ACCESS_KEY_ID="$(jq -er '.access_key.key_id' .local/terraform-s3.json)"
export AWS_SECRET_ACCESS_KEY="$(jq -er '.secret' .local/terraform-s3.json)"
BUCKET="$(terraform -chdir=bootstrap output -raw state_bucket)"
export TF_VAR_kubernetes_cluster_service_account_id="$(terraform -chdir=bootstrap output -raw kubernetes_cluster_service_account_id)"
export TF_VAR_kubernetes_node_service_account_id="$(terraform -chdir=bootstrap output -raw kubernetes_node_service_account_id)"
read -rp 'IPv4 администратора в формате x.x.x.x/32 > ' TF_VAR_admin_cidr
export TF_VAR_admin_cidr

terraform -chdir=infra init -backend-config="bucket=$BUCKET"
terraform -chdir=infra validate
terraform -chdir=infra plan -out=infra.tfplan
terraform -chdir=infra apply infra.tfplan
```

Первичное создание выполняется локально. Перед включением CI для новой установки обновите ожидаемый ID кластера в workflow и настройте секреты нового окружения. При доступности внешнего API подключитесь и установите приложение и мониторинг.

```bash
export KUBECONFIG="$HOME/.kube/config"
K8S_ID="$(terraform -chdir=infra output -raw kubernetes_cluster_id)"
yc managed-kubernetes cluster get-credentials "$K8S_ID" --external --context-name diploma-k8s
kubectl --context diploma-k8s get nodes
kubectl --context diploma-k8s apply -f kubernetes/application/namespace.yaml
kubectl --context diploma-k8s apply -f kubernetes/application/deployment.yaml
kubectl --context diploma-k8s apply -f kubernetes/application/service.yaml

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --kube-context diploma-k8s --version 96.9.5 --namespace monitoring \
  --create-namespace -f kubernetes/monitoring/values.yaml
kubectl --context diploma-k8s apply -f kubernetes/monitoring/grafana-lb.yaml
```

</details>