# 03 gp2 が既定の StorageClass でない

## Problem

- 起きたこと
  - オンボーディング研修で、EKS のクラスターに WordPress（Bitnami の chart）を入れると、Pod が `Pending` のまま進みませんでした
  - PVC が 2 つとも `Pending` で、`STORAGECLASS` の列が空でした。Pod のイベントは `pod has unbound immediate PersistentVolumeClaims` でした
- 原因
  - EKS は 1.30 から、新しく作るクラスターの `gp2` の StorageClass に既定の印（`storageclass.kubernetes.io/is-default-class`）を付けません。Kubernetes のバージョンの差ではなく、EKS の作り方が変わりました
  - chart の既定の values は StorageClass を指定しないので、PVC には既定の StorageClass が入ります。既定が無いと、PVC はどの StorageClass にも結び付きません
  - EBS CSI driver が入っていませんでした。`gp2` を名前で指定しても、Volume を作るものがいないので PVC は `Pending` のまま残ります
  - 前の試行で StatefulSet が作った MariaDB の PVC が残っていました。values を直しても、残った PVC は StorageClass の無いまま使われます
- このケースの構成
  - Floci の EKS のクラスターには StorageClass がありません。そこに EKS 1.30 以降と同じ形の `gp2` を置きます。provisioner は `kubernetes.io/aws-ebs` で、既定の印はありません
  - EBS CSI driver は Helm の chart（2.69.0）で入れます。Floci は EBS のボリュームを、ノードのコンテナに loop デバイスとして付けます
  - chart は Bitnami の WordPress 33.0.9 です。イメージの tag は chart の既定の `latest` で、バージョンは固定されません。そのため確かめるのは PVC が `Bound` になるところまでにしました
- Floci で起こしたときの違い
  - 研修では EKS のアドオンで driver を入れ、Pod Identity で権限を付けました。Floci のアドオンは記録だけで Pod を作らないので、Helm の chart で入れます
  - Floci は EC2 の API をどのキーでも通すので、driver には `test` のキーを Secret で渡します。driver の向け先は `AWS_ENDPOINT_URL` で Floci にします

```console
$ kubectl get pvc -n wordpress
NAME                       STATUS    VOLUME   CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
data-wordpress-mariadb-0   Pending                                                     <unset>                 45s
wordpress                  Pending                                                     <unset>                 45s

$ kubectl get events -n wordpress --field-selector reason=FailedBinding \
    -o custom-columns=OBJECT:.involvedObject.name,MESSAGE:.message
OBJECT                     MESSAGE
data-wordpress-mariadb-0   no persistent volumes available for this claim and no storage class is set
wordpress                  no persistent volumes available for this claim and no storage class is set
```

values で `gp2` を指定しても、driver が無いあいだは次のイベントで止まります。

```console
$ kubectl get events -n wordpress --field-selector reason=ExternalProvisioning \
    -o custom-columns=OBJECT:.involvedObject.name,MESSAGE:.message
OBJECT      MESSAGE
wordpress   Waiting for a volume to be created either by the external provisioner 'ebs.csi.aws.com' or manually by the system administrator. If volume creation is delayed, please verify that the provisioner is running and correctly registered.
```

## Solution

- StorageClass を values で指定します
  - WordPress と MariaDB の両方の `storageClass` に `gp2` を書きます
- EBS CSI driver を入れます
  - driver が入ると、`gp2` を指定した WordPress の PVC は `Bound` になります
  - 実物の EKS では EKS のアドオンで入れ、driver 専用の IAM ロールを Pod Identity で関連付けます
- 残った PVC を消してから入れ直します
  - `helm uninstall` は、StatefulSet が作った MariaDB の PVC を消しません。残したまま入れ直すと、MariaDB の PVC は StorageClass の無いまま `Pending` に残ります
  - PVC を消してから `helm install` すると、2 つとも `gp2` で `Bound` になります
- 別の方法
  - Kubernetes 1.28 以降では、あとから `gp2` に既定の印を付けると、`Pending` の PVC にも `gp2` が入ります。このケースの環境（1.36）で一度試しました
  - 実物の EKS では EBS CSI driver のアドオン（1.31.0 以降）の `defaultStorageClass.enabled` で既定の StorageClass を作れます

`fixed/values.yaml`:

```yaml
persistence:
  storageClass: gp2

mariadb:
  primary:
    persistence:
      storageClass: gp2
```

```bash
FLOCI_IP=$(docker inspect pitfalls-floci \
  --format '{{(index .NetworkSettings.Networks "pitfalls").IPAddress}}')
mise exec -- kubectl create secret generic aws-secret -n kube-system \
  --from-literal=key_id=test --from-literal=access_key=test
mise exec -- helm install aws-ebs-csi-driver aws-ebs-csi-driver \
  --repo https://kubernetes-sigs.github.io/aws-ebs-csi-driver \
  --version 2.69.0 -n kube-system -f cases/03-gp2-not-default/ebs-csi-driver-values.yaml \
  --set "controller.env[0].name=AWS_ENDPOINT_URL" \
  --set "controller.env[0].value=http://$FLOCI_IP:4566"

mise exec -- helm uninstall wordpress -n wordpress
mise exec -- kubectl delete pvc --all -n wordpress
mise exec -- helm install wordpress oci://registry-1.docker.io/bitnamicharts/wordpress \
  --version 33.0.9 -n wordpress -f cases/03-gp2-not-default/fixed/values.yaml
```

## How to Try

```bash
make verify CASE=03-gp2-not-default
```

## References

- AWS
  - [Amazon EKS User Guide（1.30 が延長サポートの一覧にあったころのバージョン）: 1.30 で `gp2` の既定の印をやめた記述](https://github.com/awsdocs/amazon-eks-user-guide/blob/cc9f9bc43fbed779da415188930f224d09539ce6/latest/ug/versioning/kubernetes-versions-extended.adoc?plain=1#L89)
  - [Amazon EKS User Guide: Use Kubernetes volume storage with Amazon EBS](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html)
- Kubernetes
  - [Storage Classes（Default StorageClass）](https://kubernetes.io/docs/concepts/storage/storage-classes/)
  - [Persistent Volumes（Retroactive default StorageClass assignment）](https://kubernetes.io/docs/concepts/storage/persistent-volumes/)
  - [StatefulSets（PersistentVolumeClaim retention）](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/)
  - [`no storage class is set` のイベントを出す処理（`pv_controller.go`）](https://github.com/kubernetes/kubernetes/blob/v1.36.7/pkg/controller/volume/persistentvolume/pv_controller.go#L355-L382)
- EBS CSI driver
  - [インストールの手順（`install.md`）](https://github.com/kubernetes-sigs/aws-ebs-csi-driver/blob/v1.69.0/docs/install.md)
  - [chart の `node.metadataSources`（`values.yaml`）](https://github.com/kubernetes-sigs/aws-ebs-csi-driver/blob/helm-chart-aws-ebs-csi-driver-2.69.0/charts/aws-ebs-csi-driver/values.yaml#L462-L463)
- Floci
  - [EKS のクラスターの StorageClass（`local-path` を外すこと）](https://github.com/floci-io/floci/blob/2.6.0/docs/services/eks.md?plain=1#L954-L958)
  - [EKS のアドオンは記録だけ](https://github.com/floci-io/floci/blob/2.6.0/docs/services/eks.md?plain=1#L216-L218)
  - [EBS のボリュームを loop デバイスで付ける仕組み](https://github.com/floci-io/floci/blob/2.6.0/docs/services/ec2.md?plain=1#L1401-L1403)
- Bitnami
  - [bitnami/charts: wordpress](https://github.com/bitnami/charts/tree/main/bitnami/wordpress)
