# RUNBOOK: 올리기 / 배포 / 내리기

계정 `027457927660`, 리전 `ap-southeast-2`, AWS CLI 프로필 `BB` 기준입니다. 명령은 레포 루트에서 PowerShell로 실행합니다.

```powershell
$env:AWS_PROFILE="BB"; $env:AWS_REGION="ap-southeast-2"
```

조직 SCP로 `ap-southeast-2` 외 리전은 막혀 있습니다.

2026-12-17 기준 **bootstrap만 남기고 모두 destroy된 상태**입니다(4장을 이 날 실행해 확인). 다시 올릴 때는 2-2부터 시작합니다.

## 1. 구성

| 스택 | 디렉터리 | apply 방법 | state |
|---|---|---|---|
| bootstrap | `IaC/bootstrap` | **로컬에서만** | 로컬 `IaC/bootstrap/terraform.tfstate` |
| infra | `IaC/` | `iac.yml` (plan → 승인 → apply) | S3 `iac/terraform.tfstate` |
| platform | `IaC/platform` | `iac.yml` (infra 다음, 같은 job) | S3 `platform/terraform.tfstate` |
| serverless | `Serverless/terraform` | `serverless.yml` (테스트·패키징 → 승인 → apply) | S3 `serverless/terraform.tfstate` |
| app | `App/` | `app-ci.yml` → ECR → 태그 커밋 → Argo CD | Git (`App/k8s`) |

- bootstrap: state 버킷, 락 테이블, GitHub OIDC provider, `bb-github-tf-plan`(읽기 전용, main 브랜치만), `bb-github-tf-apply`(관리자, `production` environment만).
- platform: AWS Load Balancer Controller → External Secrets Operator → Argo CD → Application `petclinic`.
- DB 비밀번호는 Terraform이 만들어 Secrets Manager `bb/app/postgres`에 둡니다. state에도 들어가므로 tfstate/tfplan은 커밋하거나 아티팩트로 올리지 마세요.

GitHub 설정(destroy해도 남음): 레포 변수 `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_ROLE_ARN`, `AWS_ECR_ROLE_ARN`, environment `production`(승인자 Interludeal, `main`만).

## 2. 처음부터 올리기

### 2-1. bootstrap (로컬)

```powershell
terraform -chdir=IaC/bootstrap init
```

```powershell
terraform -chdir=IaC/bootstrap apply
```

apply 후 `IaC/bootstrap/terraform.tfstate`(gitignore됨)를 안전한 곳에 백업하세요. 잃어버리면 destroy 전에 `terraform import`로 버킷, 락 테이블, OIDC provider, 두 CI 역할과 그 정책을 다시 가져와야 합니다.

`11 to add`가 기대값입니다. 오래된 로컬 `terraform.tfstate`가 남아 있어도 refresh에서 빠지고 전부 생성으로 나옵니다. 버킷을 지운 직후라 `BucketAlreadyExists` / `OperationAborted`가 나면 기다렸다가 다시 apply하세요.

### 2-2. infra + platform

```powershell
gh workflow run iac.yml --ref main
```

Actions 화면에서 plan(infra 46개 생성)을 확인하고 **Review deployments → production**을 승인합니다. 승인 뒤 apply는 15분 정도 걸립니다. platform plan(4개)은 클러스터가 있어야 해서 apply 로그에 나옵니다.

### 2-3. app

destroy 뒤에는 ECR이 비어 있고 `App/k8s`의 태그는 없어진 이미지를 가리킵니다. CI를 돌리면 새 이미지를 push하고 태그를 커밋합니다.

```powershell
gh workflow run app-ci.yml --ref main
```

### 2-4. serverless

`visits` 테이블은 백엔드가 기동하면서 만들므로 app 다음에 올립니다.

```powershell
gh workflow run serverless.yml --ref main
```

`production` 승인 후 apply됩니다(10개 생성).

### 2-5. 확인

```powershell
aws eks update-kubeconfig --name bb-eks
```

```powershell
kubectl get nodes; kubectl get pods -A; kubectl -n argocd get applications
```

```powershell
$alb = kubectl -n app get ingress petclinic -o "jsonpath={.status.loadBalancer.ingress[0].hostname}"; "http://$alb/"
```

```powershell
curl.exe -s "http://$alb/petclinic/api/owners"
```

```powershell
curl.exe -s -o NUL -w "%{http_code}`n" "http://$alb/?q=<script>alert(1)</script>"
```

마지막 명령은 WAF가 막아 `403`이어야 합니다.

SQS → Lambda → DB:

```powershell
$q = aws sqs get-queue-url --queue-name bb-sqs-postgres-consumer-queue --query QueueUrl --output text
```

```powershell
'{"petId":1,"visitDate":"2026-12-16","description":"sqs test"}' | Set-Content -NoNewline msg.json; aws sqs send-message --queue-url $q --message-body file://msg.json; Remove-Item msg.json
```

```powershell
curl.exe -s "http://$alb/petclinic/api/visits"
```

실패한 메시지는 3번 재시도 후 `bb-sqs-postgres-consumer-dlq`에 쌓입니다. 로그는 `aws logs tail /aws/lambda/bb-sqs-postgres-consumer-fn`.

## 3. 평소 작업

- **App 변경**: `main`에 push하면 끝입니다. kubectl은 필요 없습니다. 태그는 `<sha>-<run_id>-<attempt>`라 재실행해도 겹치지 않습니다.
- **CI가 main에 태그 커밋을 만듭니다.** 다음 push 전에 `git pull --rebase`를 하세요.
- **IaC 변경**: PR에서는 fmt/validate만 돕니다. `main`에 들어가면 plan → 승인 → apply. `IaC/bootstrap` 변경은 로컬에서 apply합니다.
- **DAST**: App CI의 ZAP baseline 리포트는 실행 화면의 `zap_scan` 아티팩트입니다(실패 처리·이슈 생성 없음).
- **Argo CD 화면**(외부 비공개): `kubectl -n argocd port-forward svc/argocd-server 8080:443`, 계정 `admin`, 비밀번호는 `argocd-initial-admin-secret` 시크릿.
- **DB 호스트 접속**: `terraform -chdir=IaC output postgres_ssm_connect_command` (SSH 키 없음).

## 4. 내리기

순서를 지켜야 합니다. **Argo CD Application과 Ingress 삭제 → ALB 삭제 확인 → serverless → platform → infra** (필요하면 마지막에 bootstrap). ALB는 terraform state에 없어서 남으면 VPC 삭제가 막히고 계속 과금됩니다.

### 4-0. 준비와 개수 확인

대기 중인 Actions 실행(특히 승인 대기)이 있으면 취소하세요. 승인되면 다시 만들어집니다.

```powershell
gh run list --limit 10
```

지우기 전에 세 스택의 개수를 확인합니다. 기대값은 serverless **10**, platform **4**, infra **46**이고, 다르면 멈추고 원인을 확인하세요.

```powershell
foreach ($d in "Serverless/terraform","IaC/platform","IaC") { terraform "-chdir=$d" init -input=false | Out-Null; "$d  $(terraform "-chdir=$d" plan -destroy -input=false -no-color | Select-String '^Plan:')" }
```

### 4-1. Application과 Ingress

Application을 먼저 지웁니다. Ingress만 지우면 Argo CD가 다시 만듭니다. Application에 finalizer가 있어 Ingress까지 함께 지워집니다(실측: 명령 16초, ALB·타깃 그룹·보안 그룹까지 30초 이내). 먼저 `aws eks update-kubeconfig --name bb-eks`가 되어 있어야 합니다.

```powershell
kubectl -n argocd delete application petclinic
```

```powershell
kubectl get ingress -A
```

남은 Ingress가 있으면 `kubectl delete ingress --all -A`.

### 4-2. ALB·타깃 그룹·보안 그룹 삭제 확인

아래 세 결과가 **모두** 빌 때까지 platform을 destroy하지 마세요. 보안 그룹(`k8s-app-petclini-*`, `k8s-traffic-bbeks-*`)은 LB Controller가 만든 것이라 terraform state에 없고, 컨트롤러를 먼저 지우면 아무도 치우지 않아 VPC 삭제가 막힙니다.

```powershell
aws elbv2 describe-load-balancers --query "LoadBalancers[].LoadBalancerName" --output text
```

```powershell
aws elbv2 describe-target-groups --query "TargetGroups[].TargetGroupName" --output text
```

```powershell
aws ec2 describe-security-groups --filters Name=tag-key,Values=elbv2.k8s.aws/cluster --query "SecurityGroups[].[GroupId,GroupName]" --output text
```

10분이 지나도 남아 있으면 `kubectl -n kube-system logs deploy/aws-load-balancer-controller`를 확인하세요.

### 4-3. serverless → platform → infra

```powershell
terraform -chdir=Serverless/terraform init; terraform -chdir=Serverless/terraform destroy
```

serverless는 VPC Lambda의 ENI가 빠지느라 보안 그룹 삭제에 시간이 걸립니다(실측 5분, 더 길어질 수 있음).

실측 시간은 serverless 5분, platform 2분, infra 11분(노드 그룹 8분, IGW 6분)입니다. **중간에 끊지 마세요.** 끊기면 state 락이 남습니다(`terraform force-unlock <LOCK_ID>`).

```powershell
terraform -chdir=IaC/platform init; terraform -chdir=IaC/platform destroy
```

`These resources were kept due to the resource policy`(Argo CD CRD 3개) 경고는 정상입니다. 클러스터를 지우면 같이 없어집니다.

```powershell
terraform -chdir=IaC init; terraform -chdir=IaC destroy
```

```powershell
terraform -chdir=IaC state list
```

마지막 결과가 비어 있지 않으면 bootstrap을 지우지 말고 `destroy`를 다시 실행하세요. 시크릿은 복구 대기 0일이라 바로 같은 이름으로 다시 만들 수 있습니다. KMS 키는 `PendingDeletion`(30일, 과금 없음)이 됩니다.

내려둔 동안 `App/**`를 push하면 App CI의 push 단계가 실패합니다(정상).

### 4-4. bootstrap (완전히 정리할 때만)

지우면 GitHub Actions가 AWS에 로그인할 수 없습니다. 유지 비용은 거의 0입니다.

1. 버전 관리 버킷 비우기 (Git Bash):

```sh
B=bb-tfstate-027457927660
aws s3api delete-objects --bucket $B --delete "$(aws s3api list-object-versions --bucket $B --output json --query '{Objects: [Versions, DeleteMarkers][][].{Key: Key, VersionId: VersionId}}')"
```

2. `IaC/bootstrap/main.tf`의 `prevent_destroy = true` 두 곳을 로컬에서만 `false`로 바꾸고:

```powershell
terraform -chdir=IaC/bootstrap destroy
```

```powershell
git checkout -- IaC/bootstrap/main.tf
```

### 4-5. 잔여 확인 (모두 비어야 함)

`aws sqs list-queues --output text`는 큐가 없으면 `None`을 출력할 수 있는데, 정상입니다.

```powershell
aws eks list-clusters --query clusters --output text
aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped --query "Reservations[].Instances[].InstanceId" --output text
aws ec2 describe-volumes --query "Volumes[].VolumeId" --output text
aws ec2 describe-network-interfaces --query "NetworkInterfaces[].NetworkInterfaceId" --output text
aws ec2 describe-vpcs --filters Name=is-default,Values=false --query "Vpcs[].VpcId" --output text
aws elbv2 describe-load-balancers --query "LoadBalancers[].LoadBalancerName" --output text
aws wafv2 list-web-acls --scope REGIONAL --query "WebACLs[].Name" --output text
aws secretsmanager list-secrets --query "SecretList[].Name" --output text
aws ecr describe-repositories --query "repositories[].repositoryName" --output text
aws lambda list-functions --query "Functions[].FunctionName" --output text
aws sqs list-queues --output text
aws logs describe-log-groups --query "logGroups[].logGroupName" --output text
aws elbv2 describe-target-groups --query "TargetGroups[].TargetGroupName" --output text
aws ec2 describe-security-groups --filters Name=tag-key,Values=elbv2.k8s.aws/cluster --query "SecurityGroups[].GroupId" --output text
aws ec2 describe-addresses --query "Addresses[].PublicIp" --output text
aws ec2 describe-snapshots --owner-ids self --query "Snapshots[].SnapshotId" --output text
aws ec2 describe-nat-gateways --filter Name=state,Values=pending,available --query "NatGateways[].NatGatewayId" --output text
```

KMS 키는 `PendingDeletion`이면 정상입니다(과금 없음). `Enabled`인 고객 관리형 키가 남아 있으면 월 $1가 나갑니다.

```powershell
foreach ($k in (aws kms list-keys --query "Keys[].KeyId" --output text) -split "\s+") { aws kms describe-key --key-id $k --query "KeyMetadata.[KeyId,KeyManager,KeyState]" --output text | Select-String CUSTOMER }
```

bootstrap을 남기면 아래는 **남아 있는 것이 정상**입니다: S3 버킷 `bb-tfstate-027457927660`, DynamoDB `bb-terraform-locks`, GitHub OIDC provider, 역할 `bb-github-tf-plan` / `bb-github-tf-apply`. 비용은 사실상 0입니다.

## 5. 비용 (켜둔 상태, 대략)

| 항목 | 시간당 USD |
|---|---|
| EKS 컨트롤 플레인 | 0.10 |
| t3.small 노드 2대 | 0.053 |
| t3.micro PostgreSQL | 0.013 |
| ALB (트래픽 거의 없음) | 0.03 |
| 퍼블릭 IPv4 5개 | 0.025 |
| WAF, EBS, KMS, Secrets Manager | 0.02 |
| **합계** | **약 0.24 (하루 약 6)** |

공개 요금표 기준 추정치입니다. 크레딧 $100이면 2주 남짓이니 안 쓸 때는 내리세요. 1.36의 표준 지원이 끝나면 자동 업그레이드됩니다(`upgrade_policy = STANDARD`).

## 6. 알려진 한계

- **API에 인증이 없습니다**(`petclinic.security.enable=false`). ALB 주소를 아는 누구나 데이터를 읽고 바꿀 수 있습니다.
- 도메인이 없어 HTTP만 씁니다.
- DB는 EC2 한 대이고 백업이 없습니다. destroy하면 데이터가 사라집니다.
- SQS는 최소 한 번 전달이라 드물게 방문 기록이 중복될 수 있습니다.
- backend는 파드 1개입니다(초기 데이터 적재가 동시 실행에 안전하지 않음).
- Semgrep과 Trivy는 결과를 올리기만 하고 빌드를 막지 않습니다.
- `dynamodb_table` backend 옵션은 deprecated 경고가 나옵니다(동작은 함).
- `cluster_version` 허용 목록(`IaC/variables.tf`)은 손으로 갱신해야 합니다.
