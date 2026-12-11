# 02 Pod Identity の関連付けの重複

## Problem

- 起きたこと
  - オンボーディング研修で、Pod Identity の関連付けを Terraform で作ろうとして失敗しました
- 原因
  - 同じ namespace と ServiceAccount の組に、別のロールを指す関連付けがすでにありました
  - その関連付けは Terraform の管理の外にあり、`plan` には出てきません
- 研修で関連付けが残った理由
  - 研修では、EKS アドオンの設定から外した関連付けが残ったと記録しました
  - ただし API リファレンスによると、`UpdateAddon` に空の配列を渡すと、アドオンが持つ関連付けは消えます。Floci も消します。残った理由は確かめられていません
- このケースの構成
  - 残った関連付けを AWS CLI で作り、研修と同じ状態にします
  - ServiceAccount は、例として EBS CSI driver のもの（`kube-system` の `ebs-csi-controller-sa`）を使います

```console
ResourceInUseException: Association already exists: a-yik585gz7j9z7xx28
```

- Floci で起こしたときの違い
  - 研修のエラーは `ResourceInUseException: The service account is already associated with a different IAM role` でした。Floci は別のロールを指していても、関連付けの ID を添えた `Association already exists` を返します
  - Floci はロールの信頼ポリシーを確かめません。`pods.eks.amazonaws.com` を信頼しないロールでも関連付けを作れました

## Solution

- 残った関連付けを取り込みます
  - `fixed/` は、`broken/` に `import.tf` を足した構成です。`import` ブロックで残った関連付けを state に取り込みます
  - 関連付けの ID は実行のたびに変わるので、変数 `association_id` で渡します
- ロールを付け替えます
  - 取り込んだ関連付けの `role_arn` を、Terraform がその場で新しいロールに変えます。namespace と ServiceAccount は変えられませんが、ロールは変えられます
- 確かめます
  - `apply` は `1 imported, 0 added, 1 changed` で終わり、次の `plan` は `No changes` になります
- 研修で取った方法
  - 研修では、残った関連付けを `aws eks delete-pod-identity-association` で消してから作り直しました

```bash
cd cases/02-pod-identity-duplicate
ID=$(mise exec -- aws eks list-pod-identity-associations --cluster-name pitfalls-pod-identity \
  --namespace kube-system --service-account ebs-csi-controller-sa \
  --query "associations[0].associationId" --output text)
mise exec -- terraform -chdir=fixed apply -var "association_id=$ID"
```

## How to Try

```bash
make verify CASE=02-pod-identity-duplicate
```

## References

- AWS
  - [Amazon EKS API Reference: CreatePodIdentityAssociation](https://docs.aws.amazon.com/eks/latest/APIReference/API_CreatePodIdentityAssociation.html)
  - [Amazon EKS API Reference: UpdatePodIdentityAssociation](https://docs.aws.amazon.com/eks/latest/APIReference/API_UpdatePodIdentityAssociation.html)
  - [Amazon EKS API Reference: UpdateAddon（`podIdentityAssociations`）](https://docs.aws.amazon.com/eks/latest/APIReference/API_UpdateAddon.html)
  - [Amazon EKS User Guide: Learn how EKS Pod Identity grants pods access to AWS services](https://docs.aws.amazon.com/eks/latest/userguide/pod-identities.html)
- AWS provider
  - [aws_eks_pod_identity_association（import の ID の形）](https://registry.terraform.io/providers/hashicorp/aws/6.64.0/docs/resources/eks_pod_identity_association)
