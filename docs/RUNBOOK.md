# RUNBOOK: 인프라 apply / destroy

계정 `027457927660`, 리전 `ap-southeast-2`, AWS CLI 프로필 `BB` 기준입니다.
2026-12-16 기준으로 모든 리소스(메인 스택 + bootstrap)는 destroy되어 지출은 0원입니다. 아래 순서대로 처음부터 다시 올릴 수 있습니다.

스택은 세 개이고, 반드시 이 순서로 올리고 **역순으로** 내립니다.

| 순서 | 디렉터리 | 내용 | state 위치 |
|---|---|---|---|
| 1 | `IaC/bootstrap` | S3 state 버킷 `bb-tfstate-027457927660`, DynamoDB 락 테이블 `bb-terraform-locks` | **로컬** `IaC/bootstrap/terraform.tfstate` |
| 2 | `IaC/` | VPC, EKS(1.36, 노드 1대), Postgres EC2, ECR, KMS, IAM/IRSA, GitHub OIDC | S3 `iac/terraform.tfstate` |
| 3 | `Serverless/terraform` (선택) | SQS + Lambda consumer | S3 `serverless/terraform.tfstate` |

---

## 0. 로컬 체크아웃 최신화

먼저 로컬 변경사항이 있는지 확인하세요. **아래 reset은 로컬 변경을 지웁니다.**

```sh
git status                 # 수정/미추적 파일이 있으면 먼저 커밋하거나 다른 곳에 백업
git stash list             # 남겨둔 stash가 있는지도 확인
```

깨끗하면:

```sh
git fetch origin
git switch main
git pull --ff-only origin main
```

이 레포는 과거에 history가 재작성된 적이 있어서 `pull --ff-only`가 "Not possible to fast-forward"로 실패할 수 있습니다. 이때는 로컬 커밋 중 보존할 게 없는지 확인한 다음에만:

```sh
git log --oneline origin/main..main   # 여기 나오는 커밋은 reset 시 사라짐
git reset --hard origin/main
```

## 1. AWS 프로필 설정

모든 terraform / aws / kubectl 명령은 같은 셸에서 실행하세요.

```sh
# bash / Git Bash
export AWS_PROFILE=BB
# PowerShell
$env:AWS_PROFILE = "BB"

aws sts get-caller-identity   # Account 가 027457927660 인지 확인
```

참고: 이 계정은 조직 SCP로 `ap-southeast-2` 외 리전이 전부 막혀 있습니다(다른 리전 조회도 AccessDenied).

## 2. bootstrap apply

```sh
cd IaC/bootstrap
terraform init
terraform plan -out=tfplan      # 기대값: 5 to add
terraform apply tfplan
```

- **destroy 전에 복사해 둔 오래된 `terraform.tfstate`가 `IaC/bootstrap/`에 있어도 지우거나 옮기지 않아도 됩니다.** 2026-12-16에 실제로 확인한 결과입니다. 데스크톱 체크아웃에 남아 있던 serial 6 파일에는 리소스 5개가 기록되어 있었고, 이미 destroy된 계정을 대상으로 `terraform plan`을 돌렸습니다. refresh 단계에서 `Objects have changed outside of Terraform` / `aws_s3_bucket.tfstate has been deleted`가 표시되며 없어진 리소스가 state에서 빠졌고, 결과는 **`Plan: 5 to add, 0 to change, 0 to destroy`**로 에러 없이 정상적인 재생성 계획이었습니다. `prevent_destroy`도 생성에는 영향을 주지 않습니다. 이 메시지들은 예상된 것이니 그대로 `terraform apply tfplan` 하면 됩니다. apply가 끝나면 이 파일이 새 상태로 덮어써지므로, 그 이후의 파일을 백업하세요. 혹시 plan 결과가 `5 to add`가 아니거나 에러가 나면 apply하지 말고, 기존 파일을 다른 이름(예: `terraform.tfstate.old`)으로 옮긴 뒤 다시 plan하세요. 리소스가 실제로 없으니 빈 state로 시작해도 결과는 같습니다.
- 이 스택만 **로컬 state**(`IaC/bootstrap/terraform.tfstate`, gitignore됨)를 씁니다. 나중에 bootstrap을 destroy하려면 이 파일이 필요하니 안전한 곳에 백업해 두세요. 파일을 잃어버렸다면 destroy 전에 `terraform import aws_s3_bucket.tfstate bb-tfstate-027457927660`, `terraform import aws_dynamodb_table.locks bb-terraform-locks` 등으로 다시 가져와야 합니다.
- 버킷을 지운 직후에는 **같은 이름으로 바로 재생성이 안 될 수 있습니다**(S3 이름 해제의 전파 지연). `BucketAlreadyExists` 또는 `OperationAborted`가 나면 잠시(보통 수십 분, 길면 몇 시간) 기다렸다가 다시 apply하세요. 버킷 이름은 `IaC/versions.tf`, `Serverless/terraform/versions.tf`의 backend 블록에도 하드코딩되어 있으니 이름을 바꾸지 마세요.

## 3. 메인 스택(`IaC/`) apply

```sh
cd IaC
terraform init                  # S3 backend 연결
terraform plan -out=tfplan      # 기대값: 36 to add
terraform apply tfplan          # EKS 생성에 약 10~12분
```

- `-migrate-state`가 필요 없습니다. 새로 체크아웃한 상태라면 로컬 state가 없으니 그냥 `terraform init`이면 됩니다. `-migrate-state`는 로컬 state가 이미 있는데 S3로 옮길 때만 씁니다. 이전 S3 backend로 init했던 `.terraform/`이 남아 있어서 "Backend configuration changed"가 나오면 `terraform init -reconfigure`를 쓰세요.
- bootstrap이 없으면 init이 버킷을 못 찾아 실패합니다. 반드시 2번을 먼저 하세요.
- `Warning: Deprecated Parameter ... dynamodb_table`은 경고일 뿐이니 무시해도 됩니다.
- `cluster_version` 기본값 1.36은 `IaC/variables.tf`의 허용 목록(1.35/1.36/1.37)으로 검증됩니다. apply 전에 [EKS 표준지원 버전](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions-standard.html)을 다시 확인하세요(연장지원은 컨트롤플레인 요금이 약 6배).
- **apply는 오래 걸리니 터미널을 닫거나 Ctrl+C로 끊지 마세요.** 중간에 끊기면 AWS엔 리소스가 생기고 state엔 안 남아서 다음 apply가 "already exists"로 실패하고, DynamoDB 락도 남습니다. 락이 남았다면 `terraform force-unlock <LOCK_ID>`(에러 메시지에 ID가 나옴)로 풀고, 같은 `terraform apply`를 다시 실행하면 됩니다(destroy하지 말 것).

### apply 후 확인

```sh
terraform output
aws eks update-kubeconfig --name bb-eks --region ap-southeast-2
kubectl get nodes               # 노드 1개가 Ready
aws eks describe-cluster --name bb-eks --query 'cluster.[status,version,upgradePolicy.supportType]' --output text
# 기대값: ACTIVE  1.36  STANDARD
```

## 4. (선택) Serverless 스택 apply

```sh
cd Serverless/terraform
terraform init
terraform plan -out=tfplan      # 기대값: 7 to add (SQS, Lambda, IAM)
terraform apply tfplan
```

`vpc_subnet_ids` / `vpc_security_group_ids` / `postgres_secret_arn`의 기본값이 비어 있어서, 지금 그대로 올리면 Lambda는 VPC 밖에서 돌고 DB 연결 정보가 없습니다. 실제로 연결하려면 `terraform.tfvars`에 값을 넣으세요.

## 5. ECR 이미지 다시 push (CI)

destroy하면 ECR 레포가 이미지와 함께 지워지므로 재apply 직후 ECR은 비어 있습니다.

- GitHub 레포 변수 `AWS_ECR_ROLE_ARN`(= `arn:aws:iam::027457927660:role/bb-github-ecr-push`)은 계속 등록되어 있습니다. 롤 이름이 고정이라 재apply해도 ARN이 같으니 다시 설정할 필요는 없습니다. 확인: `gh variable list -R Interludeal/BB_Modernized-EKS-Architecture`
- 메인 스택 apply가 끝난 뒤 main 기준으로 App CI를 수동 실행하세요:

```sh
gh workflow run app-ci.yml --ref main -R Interludeal/BB_Modernized-EKS-Architecture
gh run list -w "App CI" -L 1 -R Interludeal/BB_Modernized-EKS-Architecture
gh run watch <RUN_ID> -R Interludeal/BB_Modernized-EKS-Architecture --exit-status
aws ecr describe-images --repository-name bb-backend  --query 'imageDetails[].imageTags' --output text
aws ecr describe-images --repository-name bb-frontend --query 'imageDetails[].imageTags' --output text
```

- PR에서 돌 때는 빌드만 하고 ECR push는 하지 않습니다(main push / workflow_dispatch에서만 push).
- **인프라가 내려가 있는 동안** main에 `App/**` 변경이 머지되면 CI의 push 단계가 롤이 없어서 실패합니다. 정상이며, 인프라를 다시 올린 뒤 위처럼 수동 실행하면 됩니다.

---

## 6. destroy (메인 스택 → bootstrap 순서)

**지금 떠 있는 리소스는 시간당 계속 과금됩니다** (EKS 컨트롤플레인, t3.small 노드, t3.micro Postgres, 퍼블릭 IPv4, EBS 등).

### 6-1. (나중에 ALB Controller / Ingress를 올린 경우) 앱부터 삭제

ALB Controller가 만든 ALB, 타깃그룹, 보안그룹은 terraform state에 없어서 그대로 두면 VPC/서브넷 삭제가 막힙니다. IaC destroy 전에 먼저:

```sh
kubectl delete ingress --all -A        # 또는 ArgoCD 앱 삭제
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName' --output text   # 비어야 함
```

(2026-12-16 현재는 ALB Controller를 설치한 적이 없어서 해당 없음)

### 6-2. Serverless 스택 (apply했던 경우만)

```sh
cd Serverless/terraform
terraform destroy
```

Lambda가 자동으로 만드는 로그그룹 `/aws/lambda/bb-sqs-postgres-consumer*`은 terraform이 관리하지 않으니 따로 지우세요:
`aws logs delete-log-group --log-group-name <이름>`

### 6-3. 메인 스택

```sh
cd IaC
terraform destroy               # 기대값: 36 to destroy, 약 10~12분 (노드그룹 삭제가 오래 걸림)
terraform state list            # 반드시 빈 결과인지 확인
```

ECR 레포는 `force_delete = true`라서 이미지가 있어도 지워집니다.
**state list가 비어 있지 않으면 bootstrap을 지우지 마세요.** state가 사라지면 남은 리소스를 terraform으로 정리할 수 없습니다. 원인을 고치고 `terraform destroy`를 다시 실행하세요.

### 6-4. bootstrap

버킷은 versioning이 켜져 있고 두 리소스 모두 `prevent_destroy = true`입니다.

1) 버킷의 모든 객체 버전과 delete marker 비우기 (bash):

```sh
B=bb-tfstate-027457927660
aws s3api list-object-versions --bucket $B --output json \
  --query '{Objects: [Versions, DeleteMarkers][][].{Key: Key, VersionId: VersionId}, Quiet: `true`}' > del.json
cat del.json                                        # Objects 가 null/빈 배열이면 이미 비어 있음
aws s3api delete-objects --bucket $B --delete file://del.json
aws s3api list-object-versions --bucket $B --query '[length(Versions||`[]`), length(DeleteMarkers||`[]`)]' --output text   # 0 0
rm del.json
```

(객체가 1000개를 넘으면 위를 반복하세요. 이 버킷은 state 파일 몇 개라 보통 1회면 됩니다.)

2) `prevent_destroy`를 **로컬에서만** 잠시 풀고 destroy, 끝나면 원복:

```sh
cd IaC/bootstrap
sed -i 's/prevent_destroy = true/prevent_destroy = false/' main.tf
terraform destroy               # 기대값: 5 to destroy
git checkout -- main.tf         # 보호 장치 원복. 이 변경은 절대 커밋하지 마세요
git status                      # main.tf 가 수정됨으로 나오지 않아야 함
```

### 6-5. 잔여 리소스 확인 (모두 빈 결과여야 함)

```sh
export AWS_REGION=ap-southeast-2
aws eks list-clusters --output text
aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text
aws ec2 describe-volumes --query 'Volumes[].VolumeId' --output text
aws ec2 describe-snapshots --owner-ids self --query 'Snapshots[].SnapshotId' --output text
aws ec2 describe-addresses --query 'Addresses[].PublicIp' --output text
aws ec2 describe-network-interfaces --query 'NetworkInterfaces[].NetworkInterfaceId' --output text
aws ec2 describe-nat-gateways --filter Name=state,Values=available,pending --query 'NatGateways[].NatGatewayId' --output text
aws ec2 describe-vpcs --filters Name=is-default,Values=false --query 'Vpcs[].VpcId' --output text
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName' --output text
aws elb describe-load-balancers --query 'LoadBalancerDescriptions[].LoadBalancerName' --output text
aws wafv2 list-web-acls --scope REGIONAL --query 'WebACLs[].Name' --output text
aws logs describe-log-groups --query 'logGroups[].logGroupName' --output text
aws secretsmanager list-secrets --query 'SecretList[].Name' --output text
aws ecr describe-repositories --query 'repositories[].repositoryName' --output text
aws s3api list-buckets --query 'Buckets[].Name' --output text
aws dynamodb list-tables --query TableNames --output text
aws lambda list-functions --query 'Functions[].FunctionName' --output text
aws sqs list-queues --output text
aws iam list-roles --query "Roles[?starts_with(RoleName,'bb')].RoleName" --output text
aws iam list-open-id-connect-providers --output text
# KMS: 고객관리형 키는 즉시 삭제되지 않고 PendingDeletion(30일)이 됩니다. 이 상태는 과금되지 않습니다.
for k in $(aws kms list-keys --query 'Keys[].KeyId' --output text); do aws kms describe-key --key-id $k --query 'KeyMetadata.[KeyId,KeyManager,KeyState]' --output text; done | grep CUSTOMER
```

- 기본 VPC(`172.31.0.0/16`, IsDefault=True)는 AWS가 만든 것이고 무료라서 남아 있어도 됩니다.
- KMS 키가 `Enabled` 상태로 남아 있으면 월 $1가 과금됩니다. `PendingDeletion`이면 정상입니다.

---

## 7. 아직 안 된 것

- **Phase 3 전체**: ALB Controller, External Secrets Operator, ArgoCD/addons 설치, 앱(`App/k8s`) 배포. 메인 스택은 IRSA 롤(`alb_controller_irsa_role_arn`, `eso_irsa_role_arn`)까지만 만듭니다.
- **PR #4(WAF WebACL, ESO 정책 범위 축소)**는 아직 머지/apply되지 않았습니다. 머지되면 메인 스택 plan 기대값이 37 to add로 바뀌고, WAF는 idle 기준 월 약 $7가 추가됩니다.
- **Secrets Manager 시크릿 `bb/app/postgres`**(keys `username`, `password`)는 어떤 스택도 만들지 않습니다. ESO가 동기화하려면 수동으로 만들어야 하고, 지울 때는 복구 대기기간이 있으니 `--force-delete-without-recovery`로 지워야 같은 이름으로 바로 다시 만들 수 있습니다.
- **Postgres 인증**: EC2의 Postgres에는 아직 비밀번호가 설정된 role이 없습니다. SSM 세션(`terraform output postgres_ssm_connect_command`)으로 들어가 직접 설정해야 합니다.
- Serverless 스택은 VPC/시크릿 연결 변수가 비어 있어서 실제 DB에 연결되지 않습니다.
